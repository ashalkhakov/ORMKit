/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMForm.h"
#import "ORMFormPrivate.h"
#import <CoreData/CoreData.h>

const NSUInteger ORMFormFormat = 1;
NSString * const ORMFormErrorDomain = @"ORMFormErrorDomain";

@interface ORMFormElement ()
@property (nonatomic, readwrite, copy) NSString *name;
@property (nonatomic, readwrite, copy) NSString *kind;
@property (nonatomic, readwrite, copy) NSString *schemaType;
@property (nonatomic, readwrite) NSUInteger column;
@property (nonatomic, readwrite) NSUInteger part;
@property (nonatomic, readwrite, copy) NSString *entityName;
@property (nonatomic, readwrite, copy) NSString *keyName;
@property (nonatomic, readwrite) BOOL written;
@property (nonatomic, readwrite) BOOL many;
@property (nonatomic, readwrite, copy) NSString *role;
@property (nonatomic, readwrite) BOOL given;
@property (nonatomic, readwrite, copy) NSArray<NSString *> *items;
@property (nonatomic, readwrite, copy) NSArray<NSString *> *itemLabels;
@property (nonatomic, readwrite, copy) NSArray<NSString *> *path;
@property (nonatomic, readwrite, copy) NSString *group;
@property (nonatomic, readwrite, copy) NSString *subtype;
@property (nonatomic, readwrite, copy) NSString *identifies;
@property (nonatomic, readwrite, copy) NSDictionary *aggregate;
@property (nonatomic, readwrite, strong) ORMQueryPlan *read;
@property (nonatomic, readwrite) NSUInteger readColumn;
@property (nonatomic, readwrite, copy) NSString *label;
@property (nonatomic, readwrite, copy) NSString *hint;
@property (nonatomic, readwrite) BOOL required;
@end

@implementation ORMFormElement

- (NSString *)labelOfItem:(NSString *)item
{
	NSUInteger index = item != nil ? [self.items indexOfObject:item] : NSNotFound;
	return index != NSNotFound && index < [self.itemLabels count] ? [self.itemLabels objectAtIndex:index] : item;
}

@end

#pragma mark The table

@implementation ORMForm
{
	NSDictionary *_list;
	NSDictionary<NSString *, ORMQueryPlan *> *_allChoices;
	NSDictionary<NSString *, ORMQueryPlan *> *_choicesBy;
	NSDictionary<NSString *, NSArray<NSString *> *> *_dependsOn;
	NSDictionary<NSString *, ORMForm *> *_repeats;
	NSDictionary<NSString *, ORMQueryPlan *> *_identify;
	/* A repeat's: the element its rows' key is in, and the owned object's
	 * group they are written into; nil for the anchor's. */
	NSString *_from;
	NSString *_fromGroup;
	/* A repeat's in a subtype part: written where the object is one. */
	NSString *_subtype;
	NSDictionary<NSString *, NSArray<NSString *> *> *_identifiedBy;
}

+ (instancetype)formWithPropertyList:(id)list error:(NSError **)error
{
	NSError *failure = nil;
	ORMForm *form = [[self alloc] init];
	if (![form read:list error:&failure]) {
		if (error != NULL) {
			*error = failure;
		}
		return nil;
	}
	return form;
}

- (BOOL)read:(id)list error:(NSError **)error
{
	if (![list isKindOfClass:[NSDictionary class]] || ![[list objectForKey:@"entity"] isKindOfClass:[NSString class]]
	    || ![[list objectForKey:@"elements"] isKindOfClass:[NSArray class]]) {
		*error = ORMFormError(@"Not a form's table: it names its entity and its elements.");
		return NO;
	}
	if ([[list objectForKey:@"format"] unsignedIntegerValue] > ORMFormFormat) {
		*error = ORMFormError(@"The form's table is of a later format.");
		return NO;
	}
	_list = [list copy];
	_name = [[list objectForKey:@"form"] copy];
	_entityName = [[list objectForKey:@"entity"] copy];
	_keyElement = [[list objectForKey:@"key"] copy];
	NSMutableArray *elements = [NSMutableArray array];
	for (NSDictionary *item in [list objectForKey:@"elements"]) {
		if (![item isKindOfClass:[NSDictionary class]] || ![[item objectForKey:@"name"] isKindOfClass:[NSString class]]) {
			*error = ORMFormError(@"An element has a name.");
			return NO;
		}
		ORMFormElement *element = [[ORMFormElement alloc] init];
		element.name = [item objectForKey:@"name"];
		element.kind = [item objectForKey:@"kind"] ?: @"value";
		element.schemaType = [item objectForKey:@"type"] ?: @"xsd:string";
		element.column = [item objectForKey:@"column"] != nil ? [[item objectForKey:@"column"] unsignedIntegerValue] : NSNotFound;
		element.part = [item objectForKey:@"part"] != nil ? [[item objectForKey:@"part"] unsignedIntegerValue] : NSNotFound;
		element.entityName = [item objectForKey:@"entity"];
		element.keyName = [item objectForKey:@"key"];
		element.written = [[item objectForKey:@"written"] boolValue];
		element.many = [[item objectForKey:@"many"] boolValue];
		element.given = [[item objectForKey:@"given"] boolValue];
		element.label = [item objectForKey:@"label"] ?: element.name;
		element.hint = [[item objectForKey:@"hint"] isKindOfClass:[NSString class]] ? [item objectForKey:@"hint"] : nil;
		element.required = [[item objectForKey:@"required"] boolValue];
		element.items = [[item objectForKey:@"items"] isKindOfClass:[NSArray class]] ? [item objectForKey:@"items"] : nil;
		NSArray *labels = [item objectForKey:@"itemLabels"];
		element.itemLabels = [labels isKindOfClass:[NSArray class]] && [labels count] == [element.items count] ? labels : nil;
		element.path = [[item objectForKey:@"path"] isKindOfClass:[NSArray class]] ? [item objectForKey:@"path"] : nil;
		element.group = [[item objectForKey:@"group"] isKindOfClass:[NSString class]] ? [item objectForKey:@"group"] : nil;
		element.subtype = [[item objectForKey:@"subtype"] isKindOfClass:[NSString class]] ? [item objectForKey:@"subtype"] : nil;
		element.identifies = [[item objectForKey:@"identifies"] isKindOfClass:[NSString class]] ? [item objectForKey:@"identifies"] : nil;
		element.aggregate = [[item objectForKey:@"aggregate"] isKindOfClass:[NSDictionary class]] ? [item objectForKey:@"aggregate"] : nil;
		if ([[item objectForKey:@"read"] isKindOfClass:[NSDictionary class]]) {
			element.read = [ORMQueryPlan planWithPropertyList:[item objectForKey:@"read"] error:error];
			if (element.read == nil) {
				return NO;
			}
			element.readColumn = [[item objectForKey:@"readColumn"] unsignedIntegerValue];
		}
		/* A table from before roles: what it writes entered, the rest shown. */
		element.role = [item objectForKey:@"role"]
		    ?: ([element.name isEqualToString:_keyElement ?: @""] ? @"key"
		        : [element.kind isEqualToString:@"calculated"] ? @"calculated"
		        : element.written ? @"entered" : @"shown");
		[elements addObject:element];
	}
	_elements = elements;
	if ([list objectForKey:@"read"] != nil) {
		_readPlan = [ORMQueryPlan planWithPropertyList:[list objectForKey:@"read"] error:error];
		if (_readPlan == nil) {
			return NO;
		}
	}
	NSMutableDictionary *all = [NSMutableDictionary dictionary], *by = [NSMutableDictionary dictionary];
	NSMutableDictionary *dependsOn = [NSMutableDictionary dictionary];
	NSMutableDictionary *identify = [NSMutableDictionary dictionary], *identifiedBy = [NSMutableDictionary dictionary];
	NSDictionary *choices = [list objectForKey:@"choices"] ?: @{};
	for (NSString *name in choices) {
		NSDictionary *choice = [choices objectForKey:name];
		/* Found by values entered: no choices. */
		if ([choice objectForKey:@"identify"] != nil) {
			ORMQueryPlan *plan = [ORMQueryPlan planWithPropertyList:[choice objectForKey:@"identify"] error:error];
			if (plan == nil) {
				return NO;
			}
			[identify setObject:plan forKey:name];
			[identifiedBy setObject:[choice objectForKey:@"identifiedBy"] ?: @[] forKey:name];
			continue;
		}
		ORMQueryPlan *plan = [ORMQueryPlan planWithPropertyList:[choice objectForKey:@"all"] error:error];
		if (plan == nil) {
			return NO;
		}
		[all setObject:plan forKey:name];
		if ([choice objectForKey:@"plan"] != nil) {
			plan = [ORMQueryPlan planWithPropertyList:[choice objectForKey:@"plan"] error:error];
			if (plan == nil) {
				return NO;
			}
			[by setObject:plan forKey:name];
			[dependsOn setObject:[choice objectForKey:@"dependsOn"] ?: @[] forKey:name];
		}
	}
	_allChoices = all;
	_choicesBy = by;
	_identify = identify;
	_identifiedBy = identifiedBy;
	_dependsOn = dependsOn;
	_checkedWhereSubmitted = [[list objectForKey:@"checkedWhereSubmitted"] copy] ?: @[];
	_action = [[list objectForKey:@"action"] isKindOfClass:[NSString class]] ? [[list objectForKey:@"action"] copy] : nil;
	_messages = [[list objectForKey:@"messages"] isKindOfClass:[NSDictionary class]] ? [[list objectForKey:@"messages"] copy] : nil;
	NSMutableArray *parts = [NSMutableArray array];
	for (id table in [[list objectForKey:@"with"] isKindOfClass:[NSArray class]] ? [list objectForKey:@"with"] : @[]) {
		ORMForm *part = [[ORMForm alloc] init];
		if (![part read:table error:error]) {
			return NO;
		}
		[parts addObject:part];
	}
	_parts = parts;
	_linkElement = [[list objectForKey:@"link"] copy];
	_isList = [[list objectForKey:@"list"] boolValue];
	_from = [[list objectForKey:@"from"] isKindOfClass:[NSString class]] ? [[list objectForKey:@"from"] copy] : nil;
	_fromGroup = [[list objectForKey:@"fromGroup"] isKindOfClass:[NSString class]] ? [[list objectForKey:@"fromGroup"] copy] : nil;
	_subtype = [[list objectForKey:@"subtype"] isKindOfClass:[NSString class]] ? [[list objectForKey:@"subtype"] copy] : nil;
	NSMutableDictionary *repeats = [NSMutableDictionary dictionary];
	NSDictionary *tables = [list objectForKey:@"repeats"] ?: @{};
	for (NSString *name in tables) {
		ORMForm *repeat = [[ORMForm alloc] init];
		if (![repeat read:[tables objectForKey:name] error:error]) {
			return NO;
		}
		if (repeat.linkElement == nil) {
			*error = ORMFormError([NSString stringWithFormat:@"The repeat %@ names no link to the form.", name]);
			return NO;
		}
		[repeats setObject:repeat forKey:name];
	}
	_repeats = repeats;
	return YES;
}

- (NSArray<NSString *> *)repeatNames
{
	return [[_repeats allKeys] sortedArrayUsingSelector:@selector(compare:)];
}

- (ORMForm *)repeatNamed:(NSString *)name
{
	return [_repeats objectForKey:name];
}

- (NSString *)repeatFrom:(NSString *)name
{
	ORMForm *repeat = [_repeats objectForKey:name];
	return repeat != nil ? repeat->_from : nil;
}

- (NSString *)sourceElement
{
	return _from;
}

- (NSString *)sourceGroup
{
	return _fromGroup;
}

- (id)propertyList
{
	return _list;
}

static NSMutableDictionary<NSString *, ORMForm *> *
ORMRegisteredForms(void)
{
	static NSMutableDictionary *forms;
	if (forms == nil) {
		forms = [NSMutableDictionary dictionary];
	}
	return forms;
}

+ (void)registerForm:(ORMForm *)form named:(NSString *)name
{
	@synchronized(self) {
		if (form != nil) {
			[ORMRegisteredForms() setObject:form forKey:name];
		} else {
			[ORMRegisteredForms() removeObjectForKey:name];
		}
	}
}

+ (instancetype)formNamed:(NSString *)name error:(NSError **)error
{
	@synchronized(self) {
		ORMForm *form = [ORMRegisteredForms() objectForKey:name];
		if (form != nil) {
			return form;
		}
		NSMutableArray *bundles = [NSMutableArray arrayWithObject:[NSBundle mainBundle]];
		[bundles addObjectsFromArray:[NSBundle allFrameworks]];
		[bundles addObjectsFromArray:[NSBundle allBundles]];
		NSString *path = nil;
		for (NSBundle *bundle in bundles) {
			path = path ?: [bundle pathForResource:name ofType:@"ormform"];
		}
		NSData *data = path != nil ? [NSData dataWithContentsOfFile:path] : nil;
		if (data == nil) {
			if (error != NULL) {
				*error = ORMFormError([NSString stringWithFormat:@"No bundle has %@.ormform.", name]);
			}
			return nil;
		}
		id list = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:error];
		form = list != nil ? [self formWithPropertyList:list error:error] : nil;
		if (form != nil) {
			[ORMRegisteredForms() setObject:form forKey:name];
		}
		return form;
	}
}

- (ORMFormElement *)elementNamed:(NSString *)name
{
	for (ORMFormElement *element in _elements) {
		if ([element.name isEqualToString:name]) {
			return element;
		}
	}
	return nil;
}

- (NSArray<NSString *> *)inputNames
{
	NSMutableArray *names = [NSMutableArray array];
	for (ORMFormElement *element in _elements) {
		if (element.given) {
			[names addObject:element.name];
		}
	}
	return names;
}

- (NSArray<NSString *> *)choiceNames
{
	NSMutableArray *names = [NSMutableArray array];
	for (ORMFormElement *element in _elements) {
		if ([_allChoices objectForKey:element.name] != nil) {
			[names addObject:element.name];
		}
	}
	return names;
}

- (NSArray<NSString *> *)elementsChoicesDependOn:(NSString *)name
{
	return [_dependsOn objectForKey:name] ?: @[];
}

- (ORMQueryPlan *)choicesPlanNamed:(NSString *)name values:(NSDictionary<NSString *, id> *)values error:(NSError **)error
{
	ORMQueryPlan *all = [_allChoices objectForKey:name];
	if (all == nil) {
		if (error != NULL) {
			*error = ORMFormError([NSString stringWithFormat:@"%@ has no choices.", name]);
		}
		return nil;
	}
	ORMQueryPlan *by = [_choicesBy objectForKey:name];
	for (NSString *needed in [self elementsChoicesDependOn:name]) {
		by = [[values objectForKey:needed] length] > 0 ? by : nil;
	}
	return by != nil ? [by planBinding:values error:error] : all;
}

- (NSArray<NSString *> *)identifiedNames
{
	NSMutableArray *names = [NSMutableArray array];
	for (ORMFormElement *element in _elements) {
		if ([_identify objectForKey:element.name] != nil) {
			[names addObject:element.name];
		}
	}
	return names;
}

- (NSArray<NSString *> *)elementsIdentifying:(NSString *)name
{
	return [_identifiedBy objectForKey:name] ?: @[];
}

- (ORMQueryPlan *)identifyPlanNamed:(NSString *)name values:(NSDictionary<NSString *, id> *)values error:(NSError **)error
{
	ORMQueryPlan *plan = [_identify objectForKey:name];
	if (plan == nil) {
		if (error != NULL) {
			*error = ORMFormError([NSString stringWithFormat:@"%@ is not found by values entered.", name]);
		}
		return nil;
	}
	return [plan planBinding:values error:error];
}

/* Whether nothing that finds the reference is entered. */
- (BOOL)noneIdentifying:(NSString *)name in:(NSDictionary<NSString *, id> *)values
{
	for (NSString *each in [self elementsIdentifying:name]) {
		if ([[[values objectForKey:each] description] length] > 0) {
			return NO;
		}
	}
	return YES;
}

- (NSString *)unfoundMessageNamed:(NSString *)name
{
	ORMFormElement *reference = [self elementNamed:name];
	NSMutableArray *labels = [NSMutableArray array];
	for (NSString *each in [self elementsIdentifying:name]) {
		[labels addObject:[self elementNamed:each].label ?: each];
	}
	return [NSString stringWithFormat:@"There is no %@ with that %@.", reference.entityName ?: name,
	                                  [labels componentsJoinedByString:@" and "]];
}

#pragma mark The instance

- (NSDictionary<NSString *, id> *)instanceGiven:(NSDictionary<NSString *, id> *)values
{
	NSMutableDictionary *instance = [NSMutableDictionary dictionary];
	for (ORMFormElement *element in _elements) {
		/* A flag entered and not yet set is not so: "filled the tank"
		 * unticked is false, not missing. */
		NSString *none = [element.role isEqualToString:@"entered"] && [element.schemaType hasSuffix:@"boolean"] ? @"false" : @"";
		[instance setObject:[values objectForKey:element.name] ?: none forKey:element.name];
	}
	for (NSString *name in _repeats) {
		[instance setObject:@[] forKey:name];
	}
	return [self instanceWithAggregates:instance];
}

- (NSDictionary<NSString *, id> *)instance:(NSDictionary<NSString *, id> *)instance withOwnReads:(NSDictionary<NSString *, NSArray *> *)rows
{
	NSMutableDictionary *read = [instance mutableCopy];
	for (ORMFormElement *element in _elements) {
		NSArray *row = [[rows objectForKey:element.name] firstObject];
		if (element.read == nil) {
			continue;
		}
		if (element.many) {
			/* A set of choices: each row's object picked, by its key. */
			NSMutableArray *keys = [NSMutableArray array];
			for (NSArray *each in [rows objectForKey:element.name]) {
				NSString *key = ORMFormText(element.readColumn < [each count] ? [each objectAtIndex:element.readColumn] : nil, nil,
				                            element.keyName);
				if ([key length] > 0 && ![keys containsObject:key]) {
					[keys addObject:key];
				}
			}
			[read setObject:ORMFormKeysText(keys) forKey:element.name];
			continue;
		}
		id value = element.readColumn < [row count] ? [row objectAtIndex:element.readColumn] : nil;
		[read setObject:ORMFormText(value, element.schemaType, element.keyName) forKey:element.name];
	}
	return read;
}

/* The texts at the path through rows: each row's, each of its rows' in
 * turn. */
static void
ORMFormCollect(id value, NSArray<NSString *> *path, NSMutableArray<NSString *> *into)
{
	if ([path count] == 0) {
		NSString *text = [value description];
		if ([text length] > 0) {
			[into addObject:text];
		}
		return;
	}
	if ([value isKindOfClass:[NSArray class]]) {
		for (id row in value) {
			ORMFormCollect(row, path, into);
		}
		return;
	}
	if ([value isKindOfClass:[NSDictionary class]]) {
		ORMFormCollect([value objectForKey:[path firstObject]], [path subarrayWithRange:NSMakeRange(1, [path count] - 1)], into);
	}
}

- (NSDictionary<NSString *, id> *)instanceWithAggregates:(NSDictionary<NSString *, id> *)instance
{
	NSMutableDictionary *worked = [instance mutableCopy];
	for (ORMFormElement *element in _elements) {
		NSArray *path = [element.aggregate objectForKey:@"path"];
		NSString *function = [element.aggregate objectForKey:@"function"];
		if (![path isKindOfClass:[NSArray class]] || ![function isKindOfClass:[NSString class]]) {
			continue;
		}
		NSMutableArray *texts = [NSMutableArray array];
		ORMFormCollect(instance, path, texts);
		NSDecimalNumber *sum = [NSDecimalNumber zero], *most = nil, *least = nil;
		NSUInteger count = 0;
		for (NSString *text in texts) {
			NSDecimalNumber *number = ORMFormDecimal(text);
			if (number == nil) {
				continue;
			}
			count++;
			sum = [sum decimalNumberByAdding:number];
			most = most == nil || [number compare:most] == NSOrderedDescending ? number : most;
			least = least == nil || [number compare:least] == NSOrderedAscending ? number : least;
		}
		NSString *value = @"";
		if ([function isEqualToString:@"count"]) {
			value = [NSString stringWithFormat:@"%lu", (unsigned long)count];
		} else if ([function isEqualToString:@"total"]) {
			value = [sum stringValue];
		} else if (count > 0 && [function isEqualToString:@"avg"]) {
			value = [[sum decimalNumberByDividingBy:[NSDecimalNumber decimalNumberWithMantissa:count exponent:0 isNegative:NO]] stringValue];
		} else if (count > 0) {
			value = [([function isEqualToString:@"max"] ? most : least) stringValue] ?: @"";
		}
		[worked setObject:value forKey:element.name];
	}
	return worked;
}

- (NSDictionary<NSString *, id> *)instanceOfRow:(NSArray *)row
{
	NSMutableDictionary *instance = [NSMutableDictionary dictionary];
	for (ORMFormElement *element in _elements) {
		id value = element.column < [row count] ? [row objectAtIndex:element.column] : nil;
		if (element.part != NSNotFound && [value isKindOfClass:[NSArray class]]) {
			value = element.part < [value count] ? [value objectAtIndex:element.part] : nil;
		}
		[instance setObject:ORMFormText(value, element.schemaType, element.keyName) forKey:element.name];
	}
	return instance;
}

/* The element that says which of its subtypes the object is; nil for a
 * form with no subtype parts. */
- (ORMFormElement *)subtypeElement
{
	for (ORMFormElement *element in _elements) {
		if ([element.kind isEqualToString:@"subtype"]) {
			return element;
		}
	}
	return nil;
}

- (NSArray<NSDictionary *> *)groups
{
	NSArray *groups = [_list objectForKey:@"groups"];
	return [groups isKindOfClass:[NSArray class]] ? groups : @[];
}

/* What the store says of a property, for the user. */
static NSString *
ORMFormMessage(NSError *error)
{
	if ([[error domain] isEqualToString:NSCocoaErrorDomain] && [error code] == NSValidationMissingMandatoryPropertyError) {
		return @"A value is required.";
	}
	return [error localizedDescription] ?: @"";
}

/* What a session's anchors' refusals are said under (ORMFormPrivate.h). */
+ (NSArray<NSString *> *)errorPrefixesOf:(NSArray<ORMForm *> *)forms after:(NSString *)prefix
{
	NSMutableArray *prefixes = [NSMutableArray array];
	for (NSUInteger i = 0; i < [forms count]; i++) {
		NSString *name = [[forms objectAtIndex:i] name] ?: @"";
		[prefixes addObject:i == 0 ? prefix : [NSString stringWithFormat:@"%@%@/", prefix, name]];
	}
	return prefixes;
}

/* What the error says, in the app's words where it is of a rule they say. */
- (NSString *)messageOf:(NSError *)error
{
	NSString *rule = [[error userInfo] objectForKey:@"ORMConstraint"];
	return ([rule isKindOfClass:[NSString class]] ? [_messages objectForKey:rule] : nil) ?: ORMFormMessage(error);
}

/* Whether the entity, or one it is a kind of, is the form's anchor's. */
- (BOOL)isAnchor:(NSEntityDescription *)entity
{
	for (NSEntityDescription *each = entity; each != nil; each = [each superentity]) {
		if ([[each name] isEqualToString:_entityName]) {
			return YES;
		}
	}
	return entity == nil;
}

/* Where what an error says is said: of a rule over several of the anchor's
 * properties (ORMKeys: a driver who does not drive the vehicle), at the
 * first of them the form enters, not at what it is given, which the user
 * cannot change; at its one property (NSValidationKeyErrorKey) where that
 * is an element; else of the form, "". */
- (NSString *)elementOfError:(NSError *)error
{
	NSDictionary *info = [error userInfo];
	id object = [info objectForKey:NSValidationObjectErrorKey];
	if ([object respondsToSelector:@selector(entity)] && ![self isAnchor:[object entity]]) {
		return @"";
	}
	NSArray *keys = [info objectForKey:@"ORMKeys"];
	for (NSString *key in [keys isKindOfClass:[NSArray class]] ? keys : @[]) {
		ORMFormElement *element = [self elementNamed:key];
		if ([element.role isEqualToString:@"entered"]) {
			return key;
		}
	}
	NSString *key = [info objectForKey:NSValidationKeyErrorKey];
	ORMFormElement *element = key != nil ? [self elementNamed:key] : nil;
	return element != nil && ![element.role isEqualToString:@"given"] && ![element.role isEqualToString:@"key"] ? key : @"";
}

- (NSDictionary<NSString *, NSString *> *)elementErrorsOf:(NSError *)error
{
	NSMutableDictionary *errors = [NSMutableDictionary dictionary];
	NSArray *each = [[error userInfo] objectForKey:NSDetailedErrorsKey] ?: (error != nil ? @[ error ] : @[]);
	for (NSError *one in each) {
		[self addErrorsOf:one to:errors];
	}
	return errors;
}

- (void)addErrorsOf:(NSError *)one to:(NSMutableDictionary<NSString *, NSString *> *)errors
{
	NSString *name = [self elementOfError:one];
	NSString *said = [errors objectForKey:name];
	NSString *message = [self messageOf:one];
	[errors setObject:said != nil ? [NSString stringWithFormat:@"%@ %@", said, message] : message forKey:name];
}

@end
