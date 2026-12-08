/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMJoinedObject.h"
#import <CoreData/CoreData.h>
#import <objc/runtime.h>

@interface NSManagedObject (ORMJoinedObject)
/* The hub's value: as given (the values before a change), or as it is. */
- (id)orm_hubValueIn:(NSDictionary *)values forKey:(NSString *)key;

/* The hub's row in the entity, found by what joins it; made, with those
 * values, where there is none and create says so. nil where there is none,
 * or no value to join it by. */
- (NSManagedObject *)orm_rowOf:(ORMJoinedType *)type in:(NSString *)entity create:(BOOL)create values:(NSDictionary *)values;

/* The hub's rows in its members, by entity. */
- (NSDictionary *)orm_rowsOf:(ORMJoinedType *)type values:(NSDictionary *)values;

/* Each row joined again by the values of the one it joins to, as they are
 * now; deleted where one of those is now nil, or the row it joins to was:
 * it is no longer the instance's. */
- (void)orm_rejoin:(ORMJoinedType *)type rows:(NSDictionary *)rows;

/* An outer member's row let go of where it keeps nothing, and nothing
 * joins to it; then the one it joins to, the same way. */
- (void)orm_releaseRowOf:(ORMJoinedType *)type in:(NSString *)entity;

- (NSError *)orm_joinViolation:(NSString *)text;
@end

/* Whether the property holds anything: a to-many not empty, anything
 * else set. */
static BOOL
ORMHolds(id object, NSString *key)
{
	id value = [object valueForKey:key];
	if ([value respondsToSelector:@selector(count)]) {
		return [value count] > 0;
	}
	return value != nil;
}

#pragma mark Properties, resolved from the table

/* The getter's and setter's property: "balance", or "setBalance:"'s. */
static NSString *
ORMPropertyOf(SEL selector)
{
	NSString *name = NSStringFromSelector(selector);
	if ([name hasPrefix:@"set"] && [name hasSuffix:@":"] && [name length] > 4) {
		NSString *upper = [name substringWithRange:NSMakeRange(3, [name length] - 4)];
		return [[[upper substringToIndex:1] lowercaseString] stringByAppendingString:[upper substringFromIndex:1]];
	}
	return name;
}

static id
ORMJoinedGetter(ORMJoinedObject *self, SEL _cmd)
{
	NSArray *place = [[[[self class] joinedType] properties] objectForKey:ORMPropertyOf(_cmd)];
	return [self valueForKey:[place firstObject] in:[place lastObject]];
}

static void
ORMJoinedSetter(ORMJoinedObject *self, SEL _cmd, id value)
{
	NSArray *place = [[[[self class] joinedType] properties] objectForKey:ORMPropertyOf(_cmd)];
	[self setValue:value forKey:[place firstObject] in:[place lastObject]];
}

@implementation ORMJoinedObject

+ (NSString *)tablesName
{
	return nil;
}

+ (ORMJoinedType *)joinedType
{
	NSError *error = nil;
	ORMTables *tables = [self tablesName] != nil ? [ORMTables tablesNamed:[self tablesName] error:&error] : nil;
	ORMJoinedType *type = [tables.joined objectForKey:NSStringFromClass(self)];
	if (type == nil) {
		[NSException raise:NSInternalInconsistencyException format:@"%@ is no joined type of the tables %@: %@",
		                                                           NSStringFromClass(self), [self tablesName],
		                                                           [error localizedDescription] ?: @"none has it"];
	}
	return type;
}

+ (BOOL)resolveInstanceMethod:(SEL)selector
{
	NSString *name = NSStringFromSelector(selector);
	BOOL setter = [name hasPrefix:@"set"] && [name hasSuffix:@":"];
	if (self != [ORMJoinedObject class] && [self tablesName] != nil
	    && [[[self joinedType] properties] objectForKey:ORMPropertyOf(selector)] != nil) {
		return setter ? class_addMethod(self, selector, (IMP)ORMJoinedSetter, "v@:@")
		              : class_addMethod(self, selector, (IMP)ORMJoinedGetter, "@@:");
	}
	return [super resolveInstanceMethod:selector];
}

+ (NSArray *)allInContext:(NSManagedObjectContext *)context
{
	NSMutableArray *all = [NSMutableArray array];
	NSFetchRequest *fetch = [NSFetchRequest fetchRequestWithEntityName:[[self joinedType] hub]];
	for (NSManagedObject *object in [context executeFetchRequest:fetch error:NULL]) {
		[all addObject:[[self alloc] initWithObject:object]];
	}
	return all;
}

+ (instancetype)insertInContext:(NSManagedObjectContext *)context
{
	return [[self alloc] initWithObject:[NSEntityDescription insertNewObjectForEntityForName:[[self joinedType] hub]
	                                                                  inManagedObjectContext:context]];
}

- (instancetype)initWithObject:(NSManagedObject *)object
{
	if ((self = [super init])) {
		_object = object;
	}
	return self;
}

- (BOOL)isEqual:(id)other
{
	return [other isKindOfClass:[ORMJoinedObject class]] && [((ORMJoinedObject *)other).object isEqual:_object];
}

- (NSUInteger)hash
{
	return [_object hash];
}

/* Key-value coding of its properties: the table's, as their accessors
 * are, whatever a platform's coding finds of methods it resolves. */
- (id)valueForKey:(NSString *)key
{
	NSArray *place = [self class] != [ORMJoinedObject class] && [[self class] tablesName] != nil
		? [[[[self class] joinedType] properties] objectForKey:key] : nil;
	return place != nil ? [self valueForKey:[place firstObject] in:[place lastObject]] : [super valueForKey:key];
}

- (void)setValue:(id)value forKey:(NSString *)key
{
	NSArray *place = [self class] != [ORMJoinedObject class] && [[self class] tablesName] != nil
		? [[[[self class] joinedType] properties] objectForKey:key] : nil;
	if (place != nil) {
		[self setValue:value forKey:[place firstObject] in:[place lastObject]];
	} else {
		[super setValue:value forKey:key];
	}
}

- (NSManagedObject *)rowIn:(NSString *)entityName
{
	return [_object orm_rowOf:[[self class] joinedType] in:entityName create:NO values:nil];
}

- (id)valueForKey:(NSString *)key in:(NSString *)entityName
{
	return [[self rowIn:entityName] valueForKey:key];
}

- (void)setValue:(id)value forKey:(NSString *)key in:(NSString *)entityName
{
	ORMJoinedType *type = [[self class] joinedType];
	BOOL some = value != nil && !([value respondsToSelector:@selector(count)] && [value count] == 0);
	NSManagedObject *row = [_object orm_rowOf:type in:entityName create:some values:nil];
	if (row == nil) {
		if (some) {
			[NSException raise:NSInternalInconsistencyException format:@"%@ has no value to keep its %@ row by.",
			                                                           [[_object entity] name], entityName];
		}
		return;
	}
	NSDictionary *rows = [_object orm_rowsOf:type values:nil];
	[row setValue:value forKey:key];
	[_object orm_rejoin:type rows:rows];
	if (!some && row != _object) {
		[_object orm_releaseRowOf:type in:entityName];
	}
}

- (void)delete
{
	for (NSManagedObject *row in [[_object orm_rowsOf:[[self class] joinedType] values:nil] allValues]) {
		[[row managedObjectContext] deleteObject:row];
	}
	[[_object managedObjectContext] deleteObject:_object];
}

+ (void)prepareType:(ORMJoinedType *)type
            changed:(NSSet *)changed
         violations:(NSMutableArray<NSError *> *)violations
{
	for (NSManagedObject *hub in [changed allObjects]) {
		if (![[[hub entity] name] isEqualToString:type.hub]) {
			continue;
		}
		if ([hub isDeleted]) {
			/* Its rows by its values before the change, and by those it had
			 * when deleted: re-keyed through the class, its rows followed it. */
			NSMutableSet *rows = [NSMutableSet set];
			[rows addObjectsFromArray:[[hub orm_rowsOf:type values:[hub committedValuesForKeys:nil]] allValues]];
			[rows addObjectsFromArray:[[hub orm_rowsOf:type values:nil] allValues]];
			for (NSManagedObject *row in rows) {
				[[hub managedObjectContext] deleteObject:row];
			}
			continue;
		}
		if (![hub isInserted]) {
			[hub orm_rejoin:type rows:[hub orm_rowsOf:type values:[hub committedValuesForKeys:nil]]];
			continue;
		}
		for (NSDictionary *member in type.members) {
			if ([[member objectForKey:@"outer"] boolValue]
			    || [hub orm_rowOf:type in:[member objectForKey:@"entity"] create:YES values:nil] != nil) {
				continue;
			}
			[violations addObject:[hub orm_joinViolation:[NSString stringWithFormat:@"%@ has no value to keep its %@ row by.",
			                                                                       type.hub, [member objectForKey:@"entity"]]]];
		}
	}
}

@end

@implementation NSManagedObject (ORMJoinedObject)

/* The hub's value: as given (the values before a change), or as it is. */
- (id)orm_hubValueIn:(NSDictionary *)values forKey:(NSString *)key
{
	id value = values != nil ? [values objectForKey:key] : [self valueForKey:key];
	return value == [NSNull null] ? nil : value;
}

/* The hub's row in the entity, found by what joins it; made, with those
 * values, where there is none and create says so. nil where there is none,
 * or no value to join it by. */
- (NSManagedObject *)orm_rowOf:(ORMJoinedType *)type in:(NSString *)entity create:(BOOL)create values:(NSDictionary *)values
{
	if ([[[self entity] name] isEqualToString:entity]) {
		return self;
	}
	NSDictionary *member = [type member:entity];
	NSManagedObject *via = member != nil ? [self orm_rowOf:type in:[member objectForKey:@"via"] create:create values:values] : nil;
	if (via == nil) {
		return nil;
	}
	NSMutableArray *parts = [NSMutableArray array];
	NSMutableArray *joining = [NSMutableArray array];
	for (NSArray *pair in [member objectForKey:@"on"]) {
		id value = via == self ? [self orm_hubValueIn:values forKey:[pair firstObject]] : [via valueForKey:[pair firstObject]];
		if (value == nil) {
			return nil;
		}
		[joining addObject:value];
		[parts addObject:[NSPredicate predicateWithFormat:@"%K == %@", [pair lastObject], value]];
	}
	NSFetchRequest *fetch = [NSFetchRequest fetchRequestWithEntityName:entity];
	fetch.predicate = [NSCompoundPredicate andPredicateWithSubpredicates:parts];
	NSManagedObject *row = [[[self managedObjectContext] executeFetchRequest:fetch error:NULL] firstObject];
	if (row == nil && create) {
		row = [NSEntityDescription insertNewObjectForEntityForName:entity inManagedObjectContext:[self managedObjectContext]];
		NSArray *on = [member objectForKey:@"on"];
		for (NSUInteger i = 0; i < [on count]; i++) {
			[row setValue:[joining objectAtIndex:i] forKey:[[on objectAtIndex:i] lastObject]];
		}
	}
	return row;
}

/* The hub's rows in its members, by entity. */
- (NSDictionary *)orm_rowsOf:(ORMJoinedType *)type values:(NSDictionary *)values
{
	NSMutableDictionary *rows = [NSMutableDictionary dictionary];
	for (NSDictionary *member in type.members) {
		NSManagedObject *row = [self orm_rowOf:type in:[member objectForKey:@"entity"] create:NO values:values];
		if (row != nil) {
			[rows setObject:row forKey:[member objectForKey:@"entity"]];
		}
	}
	return rows;
}

/* Each row joined again by the values of the one it joins to, as they are
 * now; deleted where one of those is now nil, or the row it joins to was:
 * it is no longer the instance's. */
- (void)orm_rejoin:(ORMJoinedType *)type rows:(NSDictionary *)rows
{
	NSMutableSet *gone = [NSMutableSet set];
	for (NSDictionary *member in type.members) {
		NSManagedObject *row = [rows objectForKey:[member objectForKey:@"entity"]];
		NSString *viaName = [member objectForKey:@"via"];
		NSManagedObject *via = [[[self entity] name] isEqualToString:viaName] ? self : [rows objectForKey:viaName];
		if (row == nil || via == nil) {
			continue;
		}
		BOOL released = [gone containsObject:viaName];
		for (NSArray *pair in [member objectForKey:@"on"]) {
			released = released || [via valueForKey:[pair firstObject]] == nil;
		}
		if (released) {
			[[row managedObjectContext] deleteObject:row];
			[gone addObject:[member objectForKey:@"entity"]];
			continue;
		}
		for (NSArray *pair in [member objectForKey:@"on"]) {
			id value = [via valueForKey:[pair firstObject]];
			id now = [row valueForKey:[pair lastObject]];
			if (value != now && ![value isEqual:now]) {
				[row setValue:value forKey:[pair lastObject]];
			}
		}
	}
}

/* An outer member's row let go of where it keeps nothing, and nothing
 * joins to it; then the one it joins to, the same way. */
- (void)orm_releaseRowOf:(ORMJoinedType *)type in:(NSString *)entity
{
	NSDictionary *member = [type member:entity];
	if (member == nil || ![[member objectForKey:@"outer"] boolValue]) {
		return;
	}
	NSManagedObject *row = [self orm_rowOf:type in:entity create:NO values:nil];
	if (row == nil) {
		return;
	}
	for (NSString *key in [member objectForKey:@"holds"]) {
		if (ORMHolds(row, key)) {
			return;
		}
	}
	for (NSDictionary *other in type.members) {
		if ([[other objectForKey:@"via"] isEqualToString:entity]
		    && [self orm_rowOf:type in:[other objectForKey:@"entity"] create:NO values:nil] != nil) {
			return;
		}
	}
	[[row managedObjectContext] deleteObject:row];
	[self orm_releaseRowOf:type in:[member objectForKey:@"via"]];
}

- (NSError *)orm_joinViolation:(NSString *)text
{
	return [NSError errorWithDomain:NSCocoaErrorDomain
	                           code:NSManagedObjectValidationError
	                       userInfo:@{ NSLocalizedDescriptionKey: text, NSValidationObjectErrorKey: self,
		                               @"ORMConstraint": @"Joined", @"ORMKeys": @[] }];
}

@end
