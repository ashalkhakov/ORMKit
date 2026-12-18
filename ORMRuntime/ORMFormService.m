/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMFormService.h"
#import "ORMForm+Service.h"
#import "ORMQueryOData.h"
#import <CoreData/CoreData.h>
#import <ODataKit/ODataTransport.h>

/* A value of the service's JSON as the values have it: an object's (a
 * reference's) by its key. */
static NSString *
ORMFormJSONText(id value, NSString *keyName)
{
	if ([value isKindOfClass:[NSArray class]]) {
		return ORMFormJSONText([value firstObject], keyName);
	}
	if ([value isKindOfClass:[NSDictionary class]]) {
		for (NSString *name in value) {
			if ([name caseInsensitiveCompare:keyName ?: @""] == NSOrderedSame) {
				return ORMFormJSONText([value objectForKey:name], nil);
			}
		}
		return @"";
	}
	if ([value isKindOfClass:[NSString class]]) {
		return value;
	}
	if ([value isKindOfClass:[NSUUID class]]) {
		return [value UUIDString];
	}
	if ([value respondsToSelector:@selector(stringValue)]) {
		return [value stringValue];
	}
	return @"";
}

static NSError *
ORMFormServiceError(NSString *text)
{
	return [NSError errorWithDomain:ORMFormErrorDomain code:2 userInfo:@{ NSLocalizedDescriptionKey : text }];
}

/* An anchor's errors, by its elements, its prefix before them. */
static NSDictionary<NSString *, NSString *> *
ORMFormErrorsAfter(NSString *prefix, NSDictionary<NSString *, NSString *> *errors)
{
	if ([prefix length] == 0) {
		return errors;
	}
	NSMutableDictionary *said = [NSMutableDictionary dictionary];
	for (NSString *key in errors) {
		[said setObject:[errors objectForKey:key] forKey:[prefix stringByAppendingString:key]];
	}
	return said;
}

typedef void (^ORMFormRowsCompletion)(NSArray<NSArray *> *rows, NSArray *objects, NSError *error);
typedef void (^ORMFormInstanceCompletion)(NSDictionary<NSString *, id> *instance, NSError *error);
typedef void (^ORMFormSaveCompletion)(NSArray<NSString *> *keys, NSDictionary<NSString *, NSString *> *errors, NSError *error);

@implementation ORMFormService
{
	id<ODataTransport> _transport;
	/* Each exchange sent and not yet finished, and what is done when it is. */
	NSMapTable<ODataExchange *, void (^)(ODataExchange *)> *_pending;
}

- (instancetype)initWithServiceRoot:(NSURL *)root model:(NSManagedObjectModel *)model transport:(id<ODataTransport>)transport
{
	if ((self = [super init])) {
		_serviceRoot = root;
		_model = model;
		_transport = transport ?: ODataDefaultTransport();
		_pending = [NSMapTable strongToStrongObjectsMapTable];
	}
	return self;
}

#pragma mark Requests

/* The request sent; completion once it is finished. */
- (void)send:(NSURLRequest *)request completion:(void (^)(ODataExchange *exchange))completion
{
	ODataExchange *exchange = [[ODataExchange alloc] initWithRequest:request target:self action:@selector(exchangeDidFinish:)];
	[_pending setObject:[completion copy] forKey:exchange];
	[_transport startExchange:exchange];
}

- (void)exchangeDidFinish:(ODataExchange *)exchange
{
	void (^completion)(ODataExchange *) = [_pending objectForKey:exchange];
	[_pending removeObjectForKey:exchange];
	if (completion != nil) {
		completion(exchange);
	}
}

/* Every row the request reads from the service, and its objects. */
- (void)rowsOf:(ORMQueryOData *)request completion:(ORMFormRowsCompletion)completion
{
	ORMQueryODataCursor *cursor = [request cursorWithTransport:_transport serviceRoot:_serviceRoot];
	[self nextPageOf:cursor rows:[NSMutableArray array] objects:[NSMutableArray array] completion:completion];
}

- (void)nextPageOf:(ORMQueryODataCursor *)cursor
              rows:(NSMutableArray *)rows
           objects:(NSMutableArray *)objects
        completion:(ORMFormRowsCompletion)completion
{
	if (cursor.atEnd) {
		completion(rows, objects, nil);
		return;
	}
	[cursor nextPage:100 completion:^(ORMQueryResult *page, NSError *error) {
		if (page == nil && error != nil) {
			completion(nil, nil, error);
			return;
		}
		[rows addObjectsFromArray:page.rows ?: @[]];
		[objects addObjectsFromArray:page.objects ?: @[]];
		[self nextPageOf:cursor rows:rows objects:objects completion:completion];
	}];
}

/* The keys of the rows read: each row's first column's, once, in order. */
- (NSArray<NSString *> *)keysOfRows:(NSArray<NSArray *> *)rows keyName:(NSString *)keyName
{
	NSMutableArray *keys = [NSMutableArray array];
	for (NSArray *row in rows) {
		NSString *key = ORMFormJSONText([row firstObject], keyName);
		if ([key length] > 0 && ![keys containsObject:key]) {
			[keys addObject:key];
		}
	}
	return keys;
}

#pragma mark Reading

- (void)readKey:(NSString *)key
           form:(ORMForm *)form
     completion:(void (^)(NSDictionary<NSString *, id> *, NSString *, NSError *))completion
{
	NSError *error = nil;
	ORMQueryOData *request = [form readRequestForKey:key model:_model error:&error];
	if (request == nil) {
		completion(nil, nil, error);
		return;
	}
	[self rowsOf:request completion:^(NSArray<NSArray *> *rows, NSArray *objects, NSError *rowsError) {
		if (rows == nil) {
			completion(nil, nil, rowsError);
			return;
		}
		if ([rows count] == 0) {
			completion(nil, nil, ORMFormServiceError([NSString stringWithFormat:@"There is no %@ %@.", form.entityName, key]));
			return;
		}
		id object = [objects firstObject];
		NSString *etag = [object isKindOfClass:[NSDictionary class]] ? [object objectForKey:@"@odata.etag"] : nil;
		[self ownReadsOf:form key:key instance:[form instanceOfRow:[rows firstObject]]
		      completion:^(NSDictionary *instance, NSError *ownError) {
			if (instance == nil) {
				completion(nil, nil, ownError);
				return;
			}
			[self repeatsOf:form names:[form repeatNames] index:0 key:key instance:[instance mutableCopy]
			     completion:^(NSDictionary *whole, NSError *repeatsError) {
				completion(whole != nil ? [form instanceWithAggregates:whole] : nil, etag, repeatsError);
			}];
		}];
	}];
}

/* The instance with what the form reads on its own, by the key: a derived
 * value, a set of choices. */
- (void)ownReadsOf:(ORMForm *)form key:(NSString *)key instance:(NSDictionary *)instance completion:(ORMFormInstanceCompletion)completion
{
	NSMutableArray *reading = [NSMutableArray array];
	for (ORMFormElement *element in form.elements) {
		if (element.read != nil) {
			[reading addObject:element];
		}
	}
	[self read:reading index:0 of:form key:key own:[NSMutableDictionary dictionary] instance:instance completion:completion];
}

- (void)read:(NSArray<ORMFormElement *> *)elements
       index:(NSUInteger)index
          of:(ORMForm *)form
         key:(NSString *)key
         own:(NSMutableDictionary *)own
    instance:(NSDictionary *)instance
  completion:(ORMFormInstanceCompletion)completion
{
	if (index == [elements count]) {
		completion([form instance:instance withOwnReads:own], nil);
		return;
	}
	ORMFormElement *element = [elements objectAtIndex:index];
	NSError *error = nil;
	ORMQueryPlan *plan = [element.read planBinding:@{ form.keyElement ?: @"" : key ?: @"" } error:&error];
	ORMQueryOData *request = plan != nil ? [ORMQueryOData requestForPlan:plan model:_model error:&error] : nil;
	if (request == nil) {
		completion(nil, error);
		return;
	}
	[self rowsOf:request completion:^(NSArray<NSArray *> *rows, NSArray *objects, NSError *rowsError) {
		if (rows == nil) {
			completion(nil, rowsError);
			return;
		}
		[own setObject:rows forKey:element.name];
		[self read:elements index:index + 1 of:form key:key own:own instance:instance completion:completion];
	}];
}

/* Each repeat's rows, from the one at the index on, linked to the anchor or
 * to what the form reads the key of. */
- (void)repeatsOf:(ORMForm *)form
            names:(NSArray<NSString *> *)names
            index:(NSUInteger)index
              key:(NSString *)key
         instance:(NSMutableDictionary *)instance
       completion:(ORMFormInstanceCompletion)completion
{
	if (index == [names count]) {
		completion(instance, nil);
		return;
	}
	NSString *name = [names objectAtIndex:index];
	ORMForm *repeat = [form repeatNamed:name];
	NSString *linked = [form repeatFrom:name] != nil ? [[instance objectForKey:[form repeatFrom:name]] description] : key;
	if ([linked length] == 0) {
		[instance setObject:@[] forKey:name];
		[self repeatsOf:form names:names index:index + 1 key:key instance:instance completion:completion];
		return;
	}
	NSError *error = nil;
	ORMQueryOData *request = [form rowsRequestOfRepeat:name linkedTo:linked model:_model error:&error];
	if (request == nil) {
		completion(nil, error);
		return;
	}
	[self rowsOf:request completion:^(NSArray<NSArray *> *rows, NSArray *objects, NSError *rowsError) {
		if (rows == nil) {
			completion(nil, rowsError);
			return;
		}
		[self rowsOfRepeat:repeat read:rows index:0 seen:[NSMutableSet set] found:[NSMutableArray array]
		        completion:^(NSArray *found, NSError *foundError) {
			if (found == nil) {
				completion(nil, foundError);
				return;
			}
			[instance setObject:found forKey:name];
			[self repeatsOf:form names:names index:index + 1 key:key instance:instance completion:completion];
		}];
	}];
}

/* A repeat's rows from the one at the index on, each once, with its own
 * reads (an answer's options). */
- (void)rowsOfRepeat:(ORMForm *)repeat
                read:(NSArray<NSArray *> *)rows
               index:(NSUInteger)index
                seen:(NSMutableSet *)seen
               found:(NSMutableArray *)found
          completion:(void (^)(NSArray *found, NSError *error))completion
{
	if (index == [rows count]) {
		completion(found, nil);
		return;
	}
	NSDictionary *each = [repeat instanceOfRow:[rows objectAtIndex:index]];
	NSString *rowKey = [[each objectForKey:repeat.keyElement ?: @""] description] ?: @"";
	if ([rowKey length] > 0 && [seen containsObject:rowKey]) {
		[self rowsOfRepeat:repeat read:rows index:index + 1 seen:seen found:found completion:completion];
		return;
	}
	[seen addObject:rowKey];
	[self ownReadsOf:repeat key:rowKey instance:each completion:^(NSDictionary *instance, NSError *error) {
		if (instance == nil) {
			completion(nil, error);
			return;
		}
		[found addObject:instance];
		[self rowsOfRepeat:repeat read:rows index:index + 1 seen:seen found:found completion:completion];
	}];
}

- (void)choicesNamed:(NSString *)name
                form:(ORMForm *)form
              values:(NSDictionary<NSString *, id> *)values
          completion:(void (^)(NSArray<NSString *> *, NSError *))completion
{
	NSError *error = nil;
	ORMQueryOData *request = [form choicesRequestNamed:name values:values model:_model error:&error];
	if (request == nil) {
		completion(nil, error);
		return;
	}
	NSString *keyName = [form elementNamed:name].keyName;
	[self rowsOf:request completion:^(NSArray<NSArray *> *rows, NSArray *objects, NSError *rowsError) {
		completion(rows != nil ? [self keysOfRows:rows keyName:keyName] : nil, rowsError);
	}];
}

- (void)identifiedKeyNamed:(NSString *)name
                      form:(ORMForm *)form
                    values:(NSDictionary<NSString *, id> *)values
                completion:(void (^)(NSString *, NSError *))completion
{
	BOOL none = YES;
	for (NSString *each in [form elementsIdentifying:name]) {
		none = none && [[[values objectForKey:each] description] length] == 0;
	}
	if (none) {
		completion(@"", nil);
		return;
	}
	NSError *error = nil;
	ORMQueryOData *request = [form identifyRequestNamed:name values:values model:_model error:&error];
	if (request == nil) {
		completion(nil, error);
		return;
	}
	NSString *keyName = [form elementNamed:name].keyName;
	[self rowsOf:request completion:^(NSArray<NSArray *> *rows, NSArray *objects, NSError *rowsError) {
		completion(rows != nil ? ORMFormJSONText([[rows firstObject] firstObject], keyName) : nil, rowsError);
	}];
}

/* The service's values are as read: nothing more is shown through a
 * reference until the form is read again. */
- (void)throughValuesOf:(NSDictionary<NSString *, id> *)values
                   form:(ORMForm *)form
             completion:(void (^)(NSDictionary<NSString *, NSString *> *))completion
{
	completion(@{});
}

#pragma mark Saving

- (void)saveForms:(NSArray<ORMForm *> *)forms
        instances:(NSArray<NSDictionary<NSString *, id> *> *)instances
        originals:(NSArray *)originals
            etags:(NSArray *)etags
         prefixes:(NSArray<NSString *> *)prefixes
       completion:(ORMFormSaveCompletion)completion
{
	NSMutableArray<NSMutableDictionary *> *values = [NSMutableArray array];
	NSMutableArray *finding = [NSMutableArray array];
	for (NSUInteger i = 0; i < [forms count] && i < [instances count]; i++) {
		[values addObject:[[instances objectAtIndex:i] mutableCopy]];
		for (NSString *name in [[forms objectAtIndex:i] identifiedNames]) {
			[finding addObject:@[ @(i), name ]];
		}
	}
	/* What values entered find, asked of the service first; none found,
	 * refused at the first of them. */
	NSMutableDictionary *unfound = [NSMutableDictionary dictionary];
	[self identify:finding index:0 forms:forms values:values prefixes:prefixes unfound:unfound completion:^(NSError *error) {
		if (error != nil) {
			completion(nil, nil, error);
		} else if ([unfound count] > 0) {
			completion(nil, unfound, nil);
		} else if ([forms count] == 1) {
			[self saveForm:[forms firstObject] values:[values firstObject] original:[originals firstObject] etag:[etags firstObject]
			      prefix:[prefixes firstObject] ?: @"" completion:completion];
		} else {
			[self saveAnchors:forms values:values originals:originals etags:etags prefixes:prefixes completion:completion];
		}
	}];
}

/* Each reference found by values entered, from the one at the index on
 * (@[ the form's index, the reference's name ]), its key put in the form's
 * values; those none is found for, said in unfound, after their form's
 * prefix. */
- (void)identify:(NSArray<NSArray *> *)finding
           index:(NSUInteger)index
           forms:(NSArray<ORMForm *> *)forms
          values:(NSArray<NSMutableDictionary *> *)values
        prefixes:(NSArray<NSString *> *)prefixes
         unfound:(NSMutableDictionary *)unfound
      completion:(void (^)(NSError *error))completion
{
	if (index == [finding count]) {
		completion(nil);
		return;
	}
	NSUInteger i = [[[finding objectAtIndex:index] firstObject] unsignedIntegerValue];
	NSString *name = [[finding objectAtIndex:index] lastObject];
	ORMForm *form = [forms objectAtIndex:i];
	NSMutableDictionary *formValues = [values objectAtIndex:i];
	[self identifiedKeyNamed:name form:form values:formValues completion:^(NSString *key, NSError *error) {
		if (key == nil) {
			completion(error);
			return;
		}
		[formValues setObject:key forKey:name];
		NSString *first = [[form elementsIdentifying:name] firstObject];
		if ([key length] == 0 && first != nil && [[[formValues objectForKey:first] description] length] > 0) {
			NSString *prefix = i < [prefixes count] ? [prefixes objectAtIndex:i] : @"";
			[unfound setObject:[form unfoundMessageNamed:name] forKey:[prefix stringByAppendingString:first]];
		}
		[self identify:finding index:index + 1 forms:forms values:values prefixes:prefixes unfound:unfound completion:completion];
	}];
}

/* One anchor: submitted to the form's action, or saved by a POST of a new
 * object or a PATCH of what changed; refused, by its elements after the
 * prefix. */
- (void)saveForm:(ORMForm *)form
          values:(NSDictionary *)values
        original:(id)original
            etag:(id)etag
          prefix:(NSString *)prefix
      completion:(ORMFormSaveCompletion)completion
{
	NSError *error = nil;
	ORMFormRequest *save = form.action != nil
		? [form actionRequestFor:values model:_model error:&error]
		: [form saveRequestFor:values original:original != [NSNull null] ? original : nil
		                  etag:etag != [NSNull null] ? etag : nil model:_model error:&error];
	if (save == nil) {
		completion(nil, nil, error);
		return;
	}
	NSMutableURLRequest *http = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:save.path relativeToURL:_serviceRoot]];
	http.HTTPMethod = save.method;
	http.HTTPBody = [save bodyData];
	for (NSString *name in save.headers) {
		[http setValue:[save.headers objectForKey:name] forHTTPHeaderField:name];
	}
	[http setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
	[http setValue:@"return=representation" forHTTPHeaderField:@"Prefer"];
	[self send:http completion:^(ODataExchange *exchange) {
		NSInteger status = [(NSHTTPURLResponse *)exchange.URLResponse statusCode];
		if (exchange.error != nil || status == 0) {
			completion(nil, nil, exchange.error ?: ORMFormServiceError(@"The service did not answer."));
			return;
		}
		if (status >= 400) {
			NSDictionary *errors = [form elementErrorsOfResponse:exchange.data ?: [NSData data] model:self.model];
			if ([errors count] == 0) {
				errors = @{ @"" : [NSString stringWithFormat:@"The service refused it (%ld).", (long)status] };
			}
			completion(nil, ORMFormErrorsAfter(prefix, errors), nil);
			return;
		}
		NSString *key = [values objectForKey:form.keyElement];
		id answer = exchange.data != nil ? [NSJSONSerialization JSONObjectWithData:exchange.data options:0 error:NULL] : nil;
		if (form.action != nil) {
			/* The action's answer: the key of what it did, else the anchor's. */
			id value = [answer isKindOfClass:[NSDictionary class]] ? [answer objectForKey:@"value"] : nil;
			key = [value isKindOfClass:[NSString class]] || [value isKindOfClass:[NSNumber class]] ? [value description] : key;
		} else if ([key length] == 0 && answer != nil) {
			key = ORMFormJSONText(answer, form.keyElement);
		}
		completion(@[ key ?: @"" ], nil, nil);
	}];
}

/* Every anchor saved as one: a $batch of one change set, each anchor's
 * request in it; refused, by each one's elements. */
- (void)saveAnchors:(NSArray<ORMForm *> *)forms
             values:(NSArray<NSDictionary *> *)values
          originals:(NSArray *)originals
              etags:(NSArray *)etags
           prefixes:(NSArray<NSString *> *)prefixes
         completion:(ORMFormSaveCompletion)completion
{
	NSMutableArray *requests = [NSMutableArray array];
	for (NSUInteger i = 0; i < [forms count]; i++) {
		ORMForm *form = [forms objectAtIndex:i];
		id original = i < [originals count] ? [originals objectAtIndex:i] : nil;
		id etag = i < [etags count] ? [etags objectAtIndex:i] : nil;
		NSError *error = nil;
		ORMFormRequest *request = [form saveRequestFor:[values objectAtIndex:i] original:original != [NSNull null] ? original : nil
		                                          etag:etag != [NSNull null] ? etag : nil model:_model error:&error];
		if (request == nil) {
			completion(nil, nil, error);
			return;
		}
		[requests addObject:@{ @"id" : [NSString stringWithFormat:@"%lu", (unsigned long)i + 1], @"atomicityGroup" : @"anchors",
		                       @"method" : request.method, @"url" : request.path, @"headers" : request.headers,
		                       @"body" : request.body }];
	}
	NSMutableURLRequest *http = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"$batch" relativeToURL:_serviceRoot]];
	http.HTTPMethod = @"POST";
	http.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{ @"requests" : requests } options:0 error:NULL];
	[http setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
	[http setValue:@"application/json" forHTTPHeaderField:@"Accept"];
	[self send:http completion:^(ODataExchange *exchange) {
		[self anchors:forms values:values prefixes:prefixes saved:exchange completion:completion];
	}];
}

/* What the $batch's answer says of each anchor: its key, or what it was
 * refused for. */
- (void)anchors:(NSArray<ORMForm *> *)forms
         values:(NSArray<NSDictionary *> *)values
       prefixes:(NSArray<NSString *> *)prefixes
          saved:(ODataExchange *)exchange
     completion:(ORMFormSaveCompletion)completion
{
	NSInteger status = [(NSHTTPURLResponse *)exchange.URLResponse statusCode];
	id answer = exchange.data != nil ? [NSJSONSerialization JSONObjectWithData:exchange.data options:0 error:NULL] : nil;
	NSArray *responses = [answer isKindOfClass:[NSDictionary class]] ? [answer objectForKey:@"responses"] : nil;
	if (exchange.error != nil || status == 0 || (status >= 400 && ![responses isKindOfClass:[NSArray class]])) {
		if (status >= 400) {
			completion(nil, ORMFormErrorsAfter([prefixes firstObject],
			                                   [[forms firstObject] elementErrorsOfResponse:exchange.data ?: [NSData data] model:_model]),
			           nil);
			return;
		}
		completion(nil, nil, exchange.error ?: ORMFormServiceError(@"The service did not answer."));
		return;
	}
	NSMutableDictionary *errors = [NSMutableDictionary dictionary];
	NSMutableArray *keys = [NSMutableArray array];
	for (NSUInteger i = 0; i < [forms count]; i++) {
		ORMForm *form = [forms objectAtIndex:i];
		NSDictionary *response = nil;
		for (NSDictionary *each in [responses isKindOfClass:[NSArray class]] ? responses : @[]) {
			response = [[[each objectForKey:@"id"] description] isEqualToString:[NSString stringWithFormat:@"%lu", (unsigned long)i + 1]] ? each : response;
		}
		NSInteger code = [[response objectForKey:@"status"] integerValue];
		id body = [response objectForKey:@"body"];
		if (code >= 400 || response == nil) {
			NSData *data = body != nil ? [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL] : nil;
			NSDictionary *said = data != nil ? [form elementErrorsOfResponse:data model:_model]
			                                 : @{ @"" : @"The service refused it." };
			[errors addEntriesFromDictionary:ORMFormErrorsAfter(i < [prefixes count] ? [prefixes objectAtIndex:i] : @"", said)];
			[keys addObject:@""];
			continue;
		}
		NSString *key = [[values objectAtIndex:i] objectForKey:form.keyElement];
		if ([key length] == 0 && body != nil) {
			key = ORMFormJSONText(body, form.keyElement);
		}
		[keys addObject:key ?: @""];
	}
	completion([errors count] > 0 ? nil : keys, [errors count] > 0 ? errors : nil, nil);
}

@end
