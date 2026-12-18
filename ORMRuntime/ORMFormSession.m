/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMFormSession.h"
#import "ORMForm.h"
#import "ORMFormStore.h"
#import "ORMFormService.h"
#import "ORMFormPrivate.h"

/* Until done says so, the current run loop turning meanwhile: a store's
 * answer has come already; a service's comes on the run loop. */
static void
ORMFormWait(BOOL (^done)(void))
{
	while (!done()) {
		[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
	}
}

static NSError *
ORMFormSessionError(NSString *text)
{
	return [NSError errorWithDomain:ORMFormErrorDomain code:2 userInfo:@{ NSLocalizedDescriptionKey : text }];
}

@implementation ORMFormSession {
	NSMutableDictionary<NSString *, id> *_values;
	/* The object as last read, to change no more of it than was changed,
	 * and its version (If-Match), where the source keeps one. */
	NSDictionary<NSString *, id> *_original;
	NSString *_etag;
	NSDictionary<NSString *, NSString *> *_errors;
	NSString *_savedKey;
	/* Each other anchor's, by its form's name. */
	NSMutableDictionary<NSString *, NSMutableDictionary *> *_partValues;
	NSMutableDictionary<NSString *, NSString *> *_partKeys;
	NSMutableDictionary<NSString *, NSDictionary *> *_partOriginals;
	NSMutableDictionary<NSString *, NSString *> *_partEtags;
	NSMutableDictionary<NSString *, NSString *> *_partSavedKeys;
}

- (instancetype)initWithForm:(ORMForm *)form given:(NSDictionary<NSString *, NSString *> *)given
{
	if ((self = [super init])) {
		_form = form;
		_given = [given copy] ?: @{};
		_values = [[form instanceGiven:_given] mutableCopy];
		_errors = @{};
		_partValues = [NSMutableDictionary dictionary];
		_partKeys = [NSMutableDictionary dictionary];
		_partOriginals = [NSMutableDictionary dictionary];
		_partEtags = [NSMutableDictionary dictionary];
		_partSavedKeys = [NSMutableDictionary dictionary];
		for (ORMForm *part in form.parts) {
			[_partValues setObject:[[part instanceGiven:_given] mutableCopy] forKey:part.name ?: @""];
		}
	}
	return self;
}

- (void)useSource:(id<ORMFormSource>)source
{
	_source = source;
}

- (void)useContext:(NSManagedObjectContext *)context saving:(BOOL (^)(NSManagedObjectContext *, NSError **))saving
{
	_source = [[ORMFormStore alloc] initWithContext:context saving:saving];
}

- (void)useServiceRoot:(NSURL *)root model:(NSManagedObjectModel *)model transport:(id<ODataTransport>)transport
{
	_source = [[ORMFormService alloc] initWithServiceRoot:root model:model transport:transport];
}

#pragma mark The values

- (NSDictionary<NSString *, id> *)values
{
	return [_values copy];
}

- (NSString *)valueForElement:(NSString *)name
{
	return [_values objectForKey:name] ?: @"";
}

- (void)setValue:(NSString *)value forElement:(NSString *)name completion:(void (^)(void))completion
{
	[_values setObject:value ?: @"" forKey:name];
	/* A value that finds a reference's object (an order's customer, by
	 * email): found now, and what is shown through it read. */
	NSString *identifies = [_form elementNamed:name].identifies;
	BOOL through = [[_form elementNamed:name].kind isEqualToString:@"reference"] || identifies != nil;
	if (identifies == nil) {
		[self readThrough:through completion:completion];
		return;
	}
	[_source identifiedKeyNamed:identifies form:_form values:[_values copy] completion:^(NSString *key, NSError *error) {
		[self->_values setObject:key ?: @"" forKey:identifies];
		[self readThrough:through completion:completion];
	}];
}

- (void)setValue:(NSString *)value forElement:(NSString *)name
{
	__block BOOL done = NO;
	[self setValue:value forElement:name completion:^{
		done = YES;
	}];
	ORMFormWait(^BOOL {
		return done;
	});
}

/* What is shown through the references (an order's supplier's name), as
 * their objects have it now, where asked; then the completion. */
- (void)readThrough:(BOOL)asked completion:(void (^)(void))completion
{
	if (!asked) {
		completion();
		return;
	}
	[_source throughValuesOf:[_values copy] form:_form completion:^(NSDictionary<NSString *, NSString *> *through) {
		[self->_values addEntriesFromDictionary:through ?: @{}];
		completion();
	}];
}

- (void)setValues:(NSDictionary<NSString *, id> *)values
{
	_values = [values mutableCopy] ?: [NSMutableDictionary dictionary];
}

- (NSDictionary<NSString *, NSString *> *)errors
{
	return _errors;
}

- (NSString *)savedKey
{
	return _savedKey;
}

#pragma mark Opening

- (void)openWithCompletion:(void (^)(NSError *error))completion
{
	_original = nil;
	_etag = nil;
	if ([_key length] == 0) {
		_values = [[_form instanceGiven:_given] mutableCopy];
		[self readThrough:YES completion:^{
			[self openPart:0 completion:completion];
		}];
		return;
	}
	[_source readKey:_key form:_form completion:^(NSDictionary *read, NSString *etag, NSError *error) {
		if (read == nil) {
			completion(error ?: ORMFormSessionError(@"The form's object could not be read."));
			return;
		}
		self->_original = read;
		self->_etag = etag;
		self->_values = [read mutableCopy];
		[self openPart:0 completion:completion];
	}];
}

- (BOOL)open:(NSError **)error
{
	__block BOOL done = NO;
	__block NSError *failure = nil;
	[self openWithCompletion:^(NSError *openError) {
		failure = openError;
		done = YES;
	}];
	ORMFormWait(^BOOL {
		return done;
	});
	if (failure != nil && error != NULL) {
		*error = failure;
	}
	return failure == nil;
}

#pragma mark Its other anchors

- (void)setKey:(NSString *)key ofForm:(NSString *)name
{
	if (key != nil) {
		[_partKeys setObject:[key copy] forKey:name];
	} else {
		[_partKeys removeObjectForKey:name];
	}
}

- (NSDictionary<NSString *, id> *)valuesOfForm:(NSString *)name
{
	return [[_partValues objectForKey:name] copy];
}

- (void)setValue:(NSString *)value forElement:(NSString *)element ofForm:(NSString *)name
{
	[[_partValues objectForKey:name] setObject:value ?: @"" forKey:element];
}

- (NSString *)savedKeyOfForm:(NSString *)name
{
	return [_partSavedKeys objectForKey:name];
}

/* Each other anchor's values read, from the one at the index on: its
 * object's, or a new one's, the inputs in it. */
- (void)openPart:(NSUInteger)index completion:(void (^)(NSError *error))completion
{
	if (index == [_form.parts count]) {
		completion(nil);
		return;
	}
	ORMForm *part = [_form.parts objectAtIndex:index];
	NSString *name = part.name ?: @"";
	NSString *key = [_partKeys objectForKey:name];
	if ([key length] == 0) {
		[_partValues setObject:[[part instanceGiven:_given] mutableCopy] forKey:name];
		[self openPart:index + 1 completion:completion];
		return;
	}
	[_source readKey:key form:part completion:^(NSDictionary *read, NSString *etag, NSError *error) {
		if (read == nil) {
			completion(error ?: ORMFormSessionError(@"The form's object could not be read."));
			return;
		}
		[self->_partOriginals setObject:read forKey:name];
		if (etag != nil) {
			[self->_partEtags setObject:etag forKey:name];
		}
		[self->_partValues setObject:[read mutableCopy] forKey:name];
		[self openPart:index + 1 completion:completion];
	}];
}

#pragma mark Choices

- (void)choicesNamed:(NSString *)name completion:(void (^)(NSArray<NSString *> *choices, NSError *error))completion
{
	if ([_form elementNamed:name].items != nil) {
		completion([_form elementNamed:name].items, nil);
		return;
	}
	[_source choicesNamed:name form:_form values:[_values copy] completion:completion];
}

- (NSArray<NSString *> *)choicesNamed:(NSString *)name error:(NSError **)error
{
	__block BOOL done = NO;
	__block NSArray *choices = nil;
	__block NSError *failure = nil;
	[self choicesNamed:name completion:^(NSArray<NSString *> *keys, NSError *keysError) {
		choices = keys;
		failure = keysError;
		done = YES;
	}];
	ORMFormWait(^BOOL {
		return done;
	});
	if (choices == nil && error != NULL) {
		*error = failure;
	}
	return choices;
}

- (NSArray<NSDictionary<NSString *, NSString *> *> *)rowsOfRepeat:(NSString *)name
{
	NSArray *rows = [_values objectForKey:name];
	return [rows isKindOfClass:[NSArray class]] ? rows : @[];
}

- (void)setRows:(NSArray<NSDictionary<NSString *, NSString *> *> *)rows forRepeat:(NSString *)name
{
	[_values setObject:[rows copy] ?: @[] forKey:name];
	/* What is worked out over them (a total of the lines), again. */
	_values = [[_form instanceWithAggregates:_values] mutableCopy];
}

- (void)choicesNamed:(NSString *)name
            inRepeat:(NSString *)repeat
                 row:(NSUInteger)row
          completion:(void (^)(NSArray<NSString *> *choices, NSError *error))completion
{
	ORMForm *form = [_form repeatNamed:repeat];
	if ([form elementNamed:name].items != nil) {
		completion([form elementNamed:name].items, nil);
		return;
	}
	if (form == nil) {
		completion(nil, ORMFormSessionError([NSString stringWithFormat:@"The form has no repeat %@.", repeat]));
		return;
	}
	NSArray *rows = [self rowsOfRepeat:repeat];
	/* The row's values, over the form's: what its choices compare with may
	 * be the form's (a line's items, of the order's catalog). */
	NSMutableDictionary *values = [_values mutableCopy] ?: [NSMutableDictionary dictionary];
	[values addEntriesFromDictionary:row < [rows count] ? [rows objectAtIndex:row] : @{}];
	[_source choicesNamed:name form:form values:values completion:completion];
}

- (NSArray<NSString *> *)choicesNamed:(NSString *)name inRepeat:(NSString *)repeat row:(NSUInteger)row error:(NSError **)error
{
	__block BOOL done = NO;
	__block NSArray *choices = nil;
	__block NSError *failure = nil;
	[self choicesNamed:name inRepeat:repeat row:row completion:^(NSArray<NSString *> *keys, NSError *keysError) {
		choices = keys;
		failure = keysError;
		done = YES;
	}];
	ORMFormWait(^BOOL {
		return done;
	});
	if (choices == nil && error != NULL) {
		*error = failure;
	}
	return choices;
}

#pragma mark Saving

- (void)saveWithCompletion:(void (^)(BOOL saved, NSError *error))completion
{
	_errors = @{};
	_savedKey = nil;
	if (_submitting != nil) {
		NSString *made = nil;
		NSDictionary *refused = _submitting([_values copy], &made);
		if ([refused count] > 0) {
			_errors = [refused copy];
			completion(NO, nil);
			return;
		}
		_savedKey = [made copy] ?: [_values objectForKey:_form.keyElement];
		completion(YES, nil);
		return;
	}
	[ORMFormSession saveSessions:@[ self ] completion:completion];
}

/* Every anchor of the session, the form's own first: its form, its values,
 * as last read and their version, and what its refusals are said under. */
- (NSArray<ORMForm *> *)addAnchorsTo:(NSMutableArray *)instances
                           originals:(NSMutableArray *)originals
                               etags:(NSMutableArray *)etags
                            prefixes:(NSMutableArray *)prefixes
                               after:(NSString *)prefix
{
	NSArray<ORMForm *> *forms = [@[ _form ] arrayByAddingObjectsFromArray:_form.parts];
	[instances addObject:[_values copy]];
	[originals addObject:_original ?: [NSNull null]];
	[etags addObject:_etag ?: [NSNull null]];
	for (ORMForm *part in _form.parts) {
		NSString *name = part.name ?: @"";
		[instances addObject:[[_partValues objectForKey:name] copy] ?: @{}];
		[originals addObject:[_partOriginals objectForKey:name] ?: [NSNull null]];
		[etags addObject:[_partEtags objectForKey:name] ?: [NSNull null]];
	}
	[prefixes addObjectsFromArray:[ORMForm errorPrefixesOf:forms after:prefix]];
	return forms;
}

/* What its sessions' save refused that is the session's, after its prefix:
 * by its elements, as its own save says them. */
- (void)takeErrors:(NSDictionary<NSString *, NSString *> *)errors after:(NSString *)prefix
{
	NSMutableDictionary *own = [NSMutableDictionary dictionary];
	for (NSString *key in errors) {
		if ([prefix length] == 0 || [key hasPrefix:prefix]) {
			[own setObject:[errors objectForKey:key] forKey:[key substringFromIndex:[prefix length]]];
		}
	}
	_errors = [own copy];
}

/* What the session's refusals are said under, of the sessions saved
 * together: none for one alone, its place among several ("2/"). */
+ (NSString *)errorPrefixOf:(NSUInteger)index among:(NSUInteger)count
{
	return count == 1 ? @"" : [NSString stringWithFormat:@"%lu/", (unsigned long)index];
}

+ (void)saveSessions:(NSArray<ORMFormSession *> *)sessions completion:(void (^)(BOOL saved, NSError *error))completion
{
	id<ORMFormSource> source = [[sessions firstObject] source];
	for (ORMFormSession *session in sessions) {
		if (source == nil || session.source != source || session.submitting != nil) {
			completion(NO, ORMFormSessionError(@"Sessions are saved together through one source, and none is submitted."));
			return;
		}
	}
	if ([sessions count] == 0) {
		completion(YES, nil);
		return;
	}
	NSMutableArray<ORMForm *> *forms = [NSMutableArray array];
	NSMutableArray *instances = [NSMutableArray array], *originals = [NSMutableArray array], *etags = [NSMutableArray array];
	NSMutableArray *prefixes = [NSMutableArray array];
	NSMutableArray<NSArray<ORMForm *> *> *anchors = [NSMutableArray array];
	for (NSUInteger i = 0; i < [sessions count]; i++) {
		ORMFormSession *session = [sessions objectAtIndex:i];
		session->_errors = @{};
		session->_savedKey = nil;
		NSArray *own = [session addAnchorsTo:instances originals:originals etags:etags prefixes:prefixes
		                               after:[self errorPrefixOf:i among:[sessions count]]];
		[anchors addObject:own];
		[forms addObjectsFromArray:own];
	}
	[source saveForms:forms instances:instances originals:originals etags:etags prefixes:prefixes
	       completion:^(NSArray<NSString *> *keys, NSDictionary<NSString *, NSString *> *errors, NSError *error) {
		if ([errors count] > 0) {
			for (NSUInteger i = 0; i < [sessions count]; i++) {
				[[sessions objectAtIndex:i] takeErrors:errors after:[self errorPrefixOf:i among:[sessions count]]];
			}
			completion(NO, nil);
			return;
		}
		if (keys == nil) {
			completion(NO, error);
			return;
		}
		[self readBack:sessions anchors:anchors keys:keys index:0 offset:0 completion:^{
			completion(YES, nil);
		}];
	}];
}

/* Each session saved, from the one at the index on, read again: its
 * anchors' keys from the offset in keys. */
+ (void)readBack:(NSArray<ORMFormSession *> *)sessions
         anchors:(NSArray<NSArray<ORMForm *> *> *)anchors
            keys:(NSArray<NSString *> *)keys
           index:(NSUInteger)index
          offset:(NSUInteger)offset
      completion:(void (^)(void))completion
{
	if (index == [sessions count]) {
		completion();
		return;
	}
	NSArray<ORMForm *> *forms = [anchors objectAtIndex:index];
	NSRange own = NSMakeRange(MIN(offset, [keys count]), MIN([forms count], [keys count] - MIN(offset, [keys count])));
	[[sessions objectAtIndex:index] readBack:forms keys:[keys subarrayWithRange:own] index:0 completion:^{
		[self readBack:sessions anchors:anchors keys:keys index:index + 1 offset:offset + [forms count] completion:completion];
	}];
}

+ (BOOL)saveSessions:(NSArray<ORMFormSession *> *)sessions error:(NSError **)error
{
	__block BOOL done = NO;
	__block BOOL saved = NO;
	__block NSError *failure = nil;
	[self saveSessions:sessions completion:^(BOOL wasSaved, NSError *saveError) {
		saved = wasSaved;
		failure = saveError;
		done = YES;
	}];
	ORMFormWait(^BOOL {
		return done;
	});
	if (!saved && failure != nil && error != NULL) {
		*error = failure;
	}
	return saved;
}

/* Each anchor saved, from the one at the index on, read again as its source
 * now has it: its key the result. */
- (void)readBack:(NSArray<ORMForm *> *)forms keys:(NSArray<NSString *> *)keys index:(NSUInteger)index completion:(void (^)(void))completion
{
	if (index == [forms count]) {
		completion();
		return;
	}
	ORMForm *form = [forms objectAtIndex:index];
	NSString *name = form.name ?: @"";
	NSString *key = index < [keys count] ? [keys objectAtIndex:index] : @"";
	if (index == 0) {
		_savedKey = key;
		_original = nil;
	} else {
		[_partSavedKeys setObject:key forKey:name];
	}
	if ([key length] == 0) {
		[self readBack:forms keys:keys index:index + 1 completion:completion];
		return;
	}
	[_source readKey:key form:form completion:^(NSDictionary *read, NSString *etag, NSError *error) {
		if (index == 0) {
			self->_original = read;
			if (read != nil) {
				self->_etag = etag;
				self->_values = [read mutableCopy];
			}
		} else if (read != nil) {
			[self->_partOriginals setObject:read forKey:name];
			if (etag != nil) {
				[self->_partEtags setObject:etag forKey:name];
			}
			[self->_partValues setObject:[read mutableCopy] forKey:name];
		}
		[self readBack:forms keys:keys index:index + 1 completion:completion];
	}];
}

- (BOOL)save:(NSError **)error
{
	__block BOOL done = NO;
	__block BOOL saved = NO;
	__block NSError *failure = nil;
	[self saveWithCompletion:^(BOOL wasSaved, NSError *saveError) {
		saved = wasSaved;
		failure = saveError;
		done = YES;
	}];
	ORMFormWait(^BOOL {
		return done;
	});
	if (!saved && failure != nil && error != NULL) {
		*error = failure;
	}
	return saved;
}

@end
