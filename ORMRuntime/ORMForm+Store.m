/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMForm+Store.h"
#import "ORMFormPrivate.h"
#import "ORMQueryInterpreter.h"
#import <CoreData/CoreData.h>

@interface NSManagedObject (ORMForm)
/* The object as it was, where its save was refused: one made, gone. One
 * gone already (a new customer, with the new contact it cascades from) is
 * left so: it is no longer the context's to change. */
- (void)orm_putBackMade:(BOOL)made asWas:(NSDictionary *)before inContext:(NSManagedObjectContext *)context;
@end

@interface NSEntityDescription (ORMForm)
/* The object of the entity whose attribute has the value. */
- (NSManagedObject *)orm_objectWhose:(NSString *)key is:(id)value inContext:(NSManagedObjectContext *)context;

/* A new object's key, where it has none: a UUID's text, or one more than
 * the greatest whole number there is, as a service makes one. */
- (id)orm_newKey:(NSAttributeDescription *)key inContext:(NSManagedObjectContext *)context;
@end

/* What a form wrote into a context: its object, made or not, and what it
 * had; the objects it owns; its rows'; and what was wrong of its values,
 * by element. */
@interface ORMFormWriting : NSObject
@property (nonatomic, strong) ORMForm *form;
@property (nonatomic, strong) NSManagedObject *object;
@property (nonatomic) BOOL made;
@property (nonatomic, strong) NSMutableDictionary *before;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *owned;
@property (nonatomic, strong) NSMutableArray *rowObjects;
@property (nonatomic, strong) NSMutableArray *rowBefores;
@property (nonatomic, strong) NSMutableArray *rowMade;
@property (nonatomic, strong) NSMutableDictionary<NSValue *, NSString *> *rowPrefixes;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *problems;
@end

@interface ORMFormWriting (ORMForm)
/* Refused: what the writing changed, as it was. */
- (void)putBackIn:(NSManagedObjectContext *)context;
@end

@implementation ORMFormWriting
@end

@implementation ORMForm (ORMStore)

- (NSDictionary<NSString *, id> *)readKey:(NSString *)key
                                        inContext:(NSManagedObjectContext *)context
                                            error:(NSError **)error
{
	ORMQueryPlan *plan = [self.readPlan planBinding:@{ self.keyElement ?: @"": key ?: @"" } error:error];
	ORMQueryInterpreter *interpreter = [[ORMQueryInterpreter alloc] initWithModel:[[context persistentStoreCoordinator] managedObjectModel]];
	ORMQueryResult *result = plan != nil ? [interpreter executePlan:plan inContext:context error:error] : nil;
	if (result == nil) {
		return nil;
	}
	if ([result.rows count] == 0) {
		if (error != NULL) {
			*error = ORMFormError([NSString stringWithFormat:@"There is no %@ %@.", self.entityName, key]);
		}
		return nil;
	}
	NSMutableDictionary *instance = [[self instance:[self instanceOfRow:[result.rows firstObject]] readOwnOf:key
	                                     interpreter:interpreter inContext:context error:error] mutableCopy];
	if (instance == nil) {
		return nil;
	}
	ORMFormElement *kind = [self subtypeElement];
	if (kind != nil) {
		NSEntityDescription *entity = [NSEntityDescription entityForName:self.entityName inManagedObjectContext:context];
		NSAttributeDescription *keyAttribute = [[entity attributesByName] objectForKey:self.keyElement ?: @""];
		NSString *problem = nil;
		id typed = ORMFormValue(key ?: @"", keyAttribute, &problem);
		NSString *name = [[(typed != nil ? [entity orm_objectWhose:self.keyElement is:typed inContext:context] : nil) entity] name];
		[instance setObject:[kind.items containsObject:name ?: @""] ? name : @"" forKey:kind.name];
	}
	for (NSString *name in [self repeatNames]) {
		/* Linked to the anchor, or to what the form reads its key of (an
		 * owned contact, the driver): none where that has none. */
		ORMForm *repeat = [self repeatNamed:name];
		NSString *linked = repeat.sourceElement != nil ? [[instance objectForKey:repeat.sourceElement] description] : key;
		NSArray *rows = [linked length] > 0 ? [repeat rowsLinkedTo:linked inContext:context error:error] : @[];
		if (rows == nil) {
			return nil;
		}
		[instance setObject:rows forKey:name];
	}
	return [self instanceWithAggregates:instance];
}

/* The instance with what is read on its own, by the key: a derived value,
 * a set of choices. */
- (NSDictionary *)instance:(NSDictionary *)instance
                 readOwnOf:(NSString *)key
               interpreter:(ORMQueryInterpreter *)interpreter
                 inContext:(NSManagedObjectContext *)context
                     error:(NSError **)error
{
	NSMutableDictionary *own = [NSMutableDictionary dictionary];
	for (ORMFormElement *element in self.elements) {
		ORMQueryPlan *plan = element.read != nil ? [element.read planBinding:@{ self.keyElement ?: @"" : key ?: @"" } error:error] : nil;
		ORMQueryResult *read = plan != nil ? [interpreter executePlan:plan inContext:context error:error] : nil;
		if (element.read != nil && read == nil) {
			return nil;
		}
		if (read != nil) {
			[own setObject:read.rows forKey:element.name];
		}
	}
	return [self instance:instance withOwnReads:own];
}

- (NSArray<NSDictionary *> *)rowsLinkedTo:(NSString *)key inContext:(NSManagedObjectContext *)context error:(NSError **)error
{
	ORMQueryPlan *plan = [self.readPlan planBinding:@{ self.linkElement ?: @"": key ?: @"" } error:error];
	ORMQueryInterpreter *interpreter = [[ORMQueryInterpreter alloc] initWithModel:[[context persistentStoreCoordinator] managedObjectModel]];
	ORMQueryResult *result = plan != nil ? [interpreter executePlan:plan inContext:context error:error] : nil;
	if (result == nil) {
		return nil;
	}
	NSMutableArray *rows = [NSMutableArray array];
	NSMutableSet *seen = [NSMutableSet set];
	for (NSArray *row in result.rows) {
		NSDictionary *instance = [self instanceOfRow:row];
		NSString *rowKey = [instance objectForKey:self.keyElement] ?: @"";
		if ([rowKey length] > 0 && [seen containsObject:rowKey]) {
			continue;
		}
		[seen addObject:rowKey];
		/* Each row's own reads, by its key (an answer's options). */
		instance = [self instance:instance readOwnOf:rowKey interpreter:interpreter inContext:context error:error];
		if (instance == nil) {
			return nil;
		}
		[rows addObject:instance];
	}
	return rows;
}

- (NSArray<NSString *> *)choicesNamed:(NSString *)name
                               values:(NSDictionary<NSString *, id> *)values
                            inContext:(NSManagedObjectContext *)context
                                error:(NSError **)error
{
	ORMQueryPlan *plan = [self choicesPlanNamed:name values:values error:error];
	ORMQueryInterpreter *interpreter = [[ORMQueryInterpreter alloc] initWithModel:[[context persistentStoreCoordinator] managedObjectModel]];
	ORMQueryResult *result = plan != nil ? [interpreter executePlan:plan inContext:context error:error] : nil;
	if (result == nil) {
		return nil;
	}
	NSMutableArray *keys = [NSMutableArray array];
	for (NSArray *row in result.rows) {
		NSString *key = ORMFormText([row firstObject], nil, [self elementNamed:name].keyName);
		if ([key length] > 0 && ![keys containsObject:key]) {
			[keys addObject:key];
		}
	}
	return keys;
}

- (NSString *)identifiedKeyNamed:(NSString *)name
                          values:(NSDictionary<NSString *, id> *)values
                       inContext:(NSManagedObjectContext *)context
                           error:(NSError **)error
{
	if ([self noneIdentifying:name in:values]) {
		return @"";
	}
	ORMQueryPlan *plan = [self identifyPlanNamed:name values:values error:error];
	ORMQueryInterpreter *interpreter = [[ORMQueryInterpreter alloc] initWithModel:[[context persistentStoreCoordinator] managedObjectModel]];
	ORMQueryResult *result = plan != nil ? [interpreter executePlan:plan inContext:context error:error] : nil;
	if (result == nil) {
		return nil;
	}
	return ORMFormText([[result.rows firstObject] firstObject], nil, [self elementNamed:name].keyName);
}

/* The instance, each reference found by values entered set to the key of
 * the object they find; where none is, why, at the first of them. */
- (NSDictionary *)identified:(NSDictionary *)instance
                   inContext:(NSManagedObjectContext *)context
                    problems:(NSMutableDictionary<NSString *, NSString *> *)problems
                       error:(NSError **)error
{
	NSMutableDictionary *found = [instance mutableCopy];
	for (NSString *name in [self identifiedNames]) {
		NSString *key = [self identifiedKeyNamed:name values:instance inContext:context error:error];
		if (key == nil) {
			return nil;
		}
		if ([key length] == 0 && ![self noneIdentifying:name in:instance]) {
			[problems setObject:[self unfoundMessageNamed:name] forKey:[[self elementsIdentifying:name] firstObject]];
		}
		[found setObject:key forKey:name];
	}
	return found;
}

- (NSDictionary<NSString *, NSString *> *)throughValuesOf:(NSDictionary<NSString *, id> *)instance
                                                inContext:(NSManagedObjectContext *)context
{
	NSEntityDescription *entity = [NSEntityDescription entityForName:self.entityName inManagedObjectContext:context];
	NSMutableDictionary *values = [NSMutableDictionary dictionary];
	for (ORMFormElement *element in self.elements) {
		/* What finds the reference is entered, not read through it. */
		ORMFormElement *reference = element.group == nil && element.identifies == nil && [element.path count] > 1
			? [self elementNamed:[element.path firstObject]] : nil;
		if (![reference.kind isEqualToString:@"reference"]) {
			continue;
		}
		NSEntityDescription *destination = [[[entity relationshipsByName] objectForKey:reference.name] destinationEntity];
		NSAttributeDescription *key = [[destination attributesByName] objectForKey:reference.keyName ?: @""];
		NSString *problem = nil;
		id typed = ORMFormValue([[instance objectForKey:reference.name] description] ?: @"", key, &problem);
		NSManagedObject *object = typed != nil ? [destination orm_objectWhose:reference.keyName is:typed inContext:context] : nil;
		NSString *rest = [[element.path subarrayWithRange:NSMakeRange(1, [element.path count] - 1)] componentsJoinedByString:@"."];
		[values setObject:ORMFormText([object valueForKeyPath:rest], element.schemaType, element.keyName) forKey:element.name];
	}
	return values;
}

- (NSManagedObject *)save:(NSDictionary<NSString *, id> *)instance
                inContext:(NSManagedObjectContext *)context
                   errors:(NSDictionary<NSString *, NSString *> **)errors
                    error:(NSError **)error
{
	return [self save:instance inContext:context saving:nil errors:errors error:error];
}

/* The instance written into its object, found by its key or made (a key
 * given it where it has none): what was wrong of each element said under
 * its name after the prefix ("purchaseLines[1]."), what the object had
 * before kept to put back, whether it was made. nil, and why, where the
 * store has no such entity. */
- (NSManagedObject *)write:(NSDictionary *)instance
                 inContext:(NSManagedObjectContext *)context
                  problems:(NSMutableDictionary<NSString *, NSString *> *)problems
                    prefix:(NSString *)prefix
                    before:(NSMutableDictionary *)before
                      made:(BOOL *)made
                     owned:(NSMutableArray<NSDictionary *> *)owned
                     error:(NSError **)error
{
	NSEntityDescription *entity = [NSEntityDescription entityForName:self.entityName inManagedObjectContext:context];
	NSAttributeDescription *keyAttribute = [[entity attributesByName] objectForKey:self.keyElement ?: @""];
	if (entity == nil) {
		if (error != NULL) {
			*error = ORMFormError([NSString stringWithFormat:@"The store has no %@.", self.entityName]);
		}
		return nil;
	}
	NSString *problem = nil;
	id key = ORMFormValue([instance objectForKey:self.keyElement] ?: @"", keyAttribute, &problem);
	NSManagedObject *object = key != nil ? [entity orm_objectWhose:self.keyElement is:key inContext:context] : nil;
	/* Of the subtype chosen, a subentity of the anchor's; one read stays
	 * what it is. */
	ORMFormElement *kind = [self subtypeElement];
	NSString *chosen = kind != nil ? [[instance objectForKey:kind.name] description] : nil;
	NSEntityDescription *subentity = [chosen length] > 0 ? [NSEntityDescription entityForName:chosen inManagedObjectContext:context] : nil;
	if ([chosen length] > 0 && (subentity == nil || ![subentity isKindOfEntity:entity] || ![kind.items containsObject:chosen])) {
		[problems setObject:[NSString stringWithFormat:@"%@ is no kind of %@ here.", chosen, self.entityName]
		             forKey:[prefix stringByAppendingString:kind.name]];
		subentity = nil;
	}
	if (object != nil && kind != nil && [chosen length] > 0 && ![[[object entity] name] isEqualToString:chosen]) {
		[problems setObject:[NSString stringWithFormat:@"A %@ stays what it is.", [[object entity] name]]
		             forKey:[prefix stringByAppendingString:kind.name]];
	}
	*made = object == nil;
	if (*made) {
		object = [NSEntityDescription insertNewObjectForEntityForName:[subentity name] ?: self.entityName inManagedObjectContext:context];
		if (keyAttribute != nil) {
			[object setValue:key ?: [entity orm_newKey:keyAttribute inContext:context] forKey:self.keyElement];
		}
	}
	for (ORMFormElement *element in self.elements) {
		/* A repeat's link is written by the form it is in; an owned
		 * object's elements into it, below; a subtype's only where the
		 * object is one; the kind is the object's entity. */
		if ((!element.written && ![element.name isEqualToString:self.linkElement ?: @""]) || element.group != nil
		    || element == kind || ![self object:object isOf:element.subtype]) {
			continue;
		}
		NSString *refused = [self write:element text:[instance objectForKey:element.name] ?: @"" into:object
		                       property:[element.path lastObject] ?: element.name before:before context:context];
		if (refused != nil) {
			[problems setObject:refused forKey:[prefix stringByAppendingString:element.name]];
		}
	}
	[self writeGroupsOf:object instance:instance context:context problems:problems prefix:prefix owned:owned];
	return object;
}

/* The element's text set as the object's property: a reference's object
 * found by its key. What it had kept in before; why not, where it cannot. */
- (NSString *)write:(ORMFormElement *)element
               text:(NSString *)text
               into:(NSManagedObject *)object
           property:(NSString *)property
             before:(NSMutableDictionary *)before
            context:(NSManagedObjectContext *)context
{
	NSEntityDescription *entity = [object entity];
	NSString *problem = nil;
	id value = nil;
	if (element.many) {
		/* A set of choices: the objects of its keys, the whole of the
		 * relationship. */
		NSRelationshipDescription *relationship = [[entity relationshipsByName] objectForKey:property];
		NSEntityDescription *destination = [relationship destinationEntity];
		NSAttributeDescription *destinationKey = [[destination attributesByName] objectForKey:element.keyName ?: @""];
		NSMutableSet *picked = [NSMutableSet set];
		for (NSString *key in ORMFormKeysOf(text)) {
			id typed = ORMFormValue(key, destinationKey, &problem);
			NSManagedObject *one = typed != nil ? [destination orm_objectWhose:element.keyName is:typed inContext:context] : nil;
			if (one == nil) {
				problem = problem ?: [NSString stringWithFormat:@"There is no %@ %@.", [destination name] ?: element.entityName, key];
				break;
			}
			[picked addObject:one];
		}
		if (relationship == nil || ![relationship isToMany]) {
			problem = [NSString stringWithFormat:@"%@ has no %@.", [entity name], property];
		}
		if (problem != nil) {
			return problem;
		}
		[before setObject:[[object valueForKey:property] copy] ?: [NSNull null] forKey:property];
		[object setValue:picked forKey:property];
		return nil;
	}
	if ([element.kind isEqualToString:@"reference"]) {
		NSRelationshipDescription *relationship = [[entity relationshipsByName] objectForKey:property];
		NSEntityDescription *destination = [relationship destinationEntity];
		NSAttributeDescription *destinationKey = [[destination attributesByName] objectForKey:element.keyName ?: @""];
		id typed = ORMFormValue(text, destinationKey, &problem);
		value = typed != nil ? [destination orm_objectWhose:element.keyName is:typed inContext:context] : nil;
		if (relationship == nil || (typed != nil && value == nil)) {
			problem = problem ?: [NSString stringWithFormat:@"There is no %@ %@.", [destination name] ?: element.entityName, text];
		}
	} else {
		NSAttributeDescription *attribute = [[entity attributesByName] objectForKey:property];
		value = attribute != nil ? ORMFormValue(text, attribute, &problem) : nil;
		problem = attribute == nil ? [NSString stringWithFormat:@"%@ has no %@.", [entity name], property] : problem;
	}
	if (problem != nil) {
		return problem;
	}
	[before setObject:[object valueForKey:property] ?: [NSNull null] forKey:property];
	[object setValue:value forKey:property];
	return nil;
}


/* Whether the object is of the subentity (nil: the anchor's own). */
- (BOOL)object:(NSManagedObject *)object isOf:(NSString *)subentity
{
	if (subentity == nil) {
		return YES;
	}
	NSEntityDescription *entity = [[[[object entity] managedObjectModel] entitiesByName] objectForKey:subentity];
	return entity != nil && [[object entity] isKindOfEntity:entity];
}

/* Whether anything of the owned object is entered: its elements' or an
 * object's it owns in turn. */
- (BOOL)isEntered:(NSString *)group in:(NSDictionary *)instance
{
	NSString *within = [group stringByAppendingString:@"/"];
	for (ORMFormElement *element in self.elements) {
		if (element.written && ([element.group isEqualToString:group] || [element.group hasPrefix:within])
		    && [[[instance objectForKey:element.name] description] length] > 0) {
			return YES;
		}
	}
	return NO;
}

/* The objects the form owns written (a customer's contact, its address),
 * outer ones first: each the one the object above has, else made where it
 * is needed or anything of it is entered (its key given it) and set there;
 * its elements written into it. Each one changed or made, and what it
 * had, kept in owned to put back. */
- (void)writeGroupsOf:(NSManagedObject *)anchor
             instance:(NSDictionary *)instance
              context:(NSManagedObjectContext *)context
             problems:(NSMutableDictionary<NSString *, NSString *> *)problems
               prefix:(NSString *)prefix
                owned:(NSMutableArray<NSDictionary *> *)owned
{
	NSMutableDictionary<NSString *, NSManagedObject *> *objects = [NSMutableDictionary dictionary];
	for (NSDictionary *group in [self groups]) {
		NSString *name = [group objectForKey:@"name"];
		NSArray *path = [group objectForKey:@"path"];
		if (![name isKindOfClass:[NSString class]] || ![path isKindOfClass:[NSArray class]] || [path count] == 0) {
			continue;
		}
		NSString *aboveName = [path count] > 1 ? [[path subarrayWithRange:NSMakeRange(0, [path count] - 1)] componentsJoinedByString:@"/"] : nil;
		NSManagedObject *above = aboveName != nil ? [objects objectForKey:aboveName] : anchor;
		NSString *link = [path lastObject];
		NSRelationshipDescription *relationship = [[[above entity] relationshipsByName] objectForKey:link];
		if (above == nil) {
			continue;
		}
		if (relationship == nil || [relationship isToMany]) {
			[problems setObject:[NSString stringWithFormat:@"%@ has no %@.", [[above entity] name], link]
			             forKey:[prefix stringByAppendingString:name]];
			continue;
		}
		NSManagedObject *object = [above valueForKey:link];
		if (object == nil && ![[group objectForKey:@"needed"] boolValue] && ![self isEntered:name in:instance]) {
			continue;
		}
		BOOL made = object == nil;
		if (made) {
			NSEntityDescription *entity = [relationship destinationEntity];
			object = [NSEntityDescription insertNewObjectForEntityForName:[entity name] inManagedObjectContext:context];
			NSAttributeDescription *key = [[entity attributesByName] objectForKey:[group objectForKey:@"key"] ?: @""];
			if (key != nil) {
				[object setValue:[entity orm_newKey:key inContext:context] forKey:[key name]];
			}
			[owned addObject:@{ @"object" : above, @"made" : @NO, @"before" : @{ link : [NSNull null] } }];
			[above setValue:object forKey:link];
		}
		NSMutableDictionary *before = [NSMutableDictionary dictionary];
		for (ORMFormElement *element in self.elements) {
			if (!element.written || ![element.group isEqualToString:name]) {
				continue;
			}
			NSString *problem = [self write:element text:[instance objectForKey:element.name] ?: @"" into:object
			                       property:[element.path lastObject] before:before context:context];
			if (problem != nil) {
				[problems setObject:problem forKey:[prefix stringByAppendingString:element.name]];
			}
		}
		[owned addObject:@{ @"object" : object, @"made" : @(made), @"before" : before, @"group" : name }];
		[objects setObject:object forKey:name];
	}
}

/* The instance written into the context, nothing saved: its object, its
 * owned objects, its rows (those the rows no longer have deleted). nil,
 * and why, where the store has no such entity or a value cannot be read. */
- (ORMFormWriting *)writing:(NSDictionary *)instance inContext:(NSManagedObjectContext *)context error:(NSError **)error
{
	ORMFormWriting *w = [[ORMFormWriting alloc] init];
	w.form = self;
	w.problems = [NSMutableDictionary dictionary];
	w.before = [NSMutableDictionary dictionary];
	w.owned = [NSMutableArray array];
	w.rowObjects = [NSMutableArray array];
	w.rowBefores = [NSMutableArray array];
	w.rowMade = [NSMutableArray array];
	w.rowPrefixes = [NSMutableDictionary dictionary];
	/* What values entered find (an order's customer, by email). */
	instance = [self identified:instance inContext:context problems:w.problems error:error];
	if (instance == nil) {
		return nil;
	}
	BOOL made = NO;
	w.object = [self write:instance inContext:context problems:w.problems prefix:@"" before:w.before made:&made owned:w.owned error:error];
	w.made = made;
	if (w.object == nil) {
		return nil;
	}
	/* Each repeat's rows written into their objects, linked to this one;
	 * those it had and the rows no longer have, gone. A row's problem is
	 * said under "<repeat>[<index>].<element>". */
	NSString *keyText = ORMFormText([w.object valueForKey:self.keyElement ?: @""], nil, nil);
	for (NSString *name in [self repeatNames]) {
		NSArray *rows = (NSArray *)[(NSDictionary *)instance objectForKey:name];
		ORMForm *repeat = [self repeatNamed:name];
		if (![rows isKindOfClass:[NSArray class]] || repeat.isList || ![self object:w.object isOf:repeat.subtype]) {
			continue;
		}
		/* Linked to the anchor, or to the owned object they are of (a
		 * contact's phones), as written above. */
		NSManagedObject *of = w.object;
		NSString *ofKey = keyText;
		if (repeat.sourceGroup != nil) {
			of = nil;
			for (NSDictionary *each in w.owned) {
				of = [[each objectForKey:@"group"] isEqualToString:repeat.sourceGroup] ? [each objectForKey:@"object"] : of;
			}
			NSString *groupKey = nil;
			for (NSDictionary *group in [self groups]) {
				groupKey = [[group objectForKey:@"name"] isEqualToString:repeat.sourceGroup] ? [group objectForKey:@"key"] : groupKey;
			}
			if (of == nil) {
				continue;
			}
			ofKey = ORMFormText([of valueForKey:groupKey ?: @""], nil, nil);
		}
		NSMutableSet *kept = [NSMutableSet set];
		for (NSUInteger i = 0; i < [rows count]; i++) {
			NSMutableDictionary *row = [[rows objectAtIndex:i] mutableCopy];
			[row setObject:ofKey forKey:repeat.linkElement];
			NSString *prefix = [NSString stringWithFormat:@"%@[%lu].", name, (unsigned long)i];
			NSMutableDictionary *was = [NSMutableDictionary dictionary];
			BOOL rowWasMade = NO;
			NSManagedObject *rowObject = [repeat write:row inContext:context problems:w.problems prefix:prefix before:was
			                                     made:&rowWasMade owned:w.owned error:error];
			if (rowObject == nil) {
				return nil;
			}
			[kept addObject:rowObject];
			[w.rowObjects addObject:rowObject];
			[w.rowBefores addObject:was];
			[w.rowMade addObject:@(rowWasMade)];
			[w.rowPrefixes setObject:prefix forKey:[NSValue valueWithNonretainedObject:rowObject]];
		}
		NSFetchRequest *linked = [NSFetchRequest fetchRequestWithEntityName:repeat.entityName];
		[linked setPredicate:[NSPredicate predicateWithFormat:@"%K == %@", repeat.linkElement, of]];
		for (NSManagedObject *gone in [context executeFetchRequest:linked error:NULL]) {
			if (![kept containsObject:gone]) {
				[context deleteObject:gone];
			}
		}
	}
	return w;
}

/* What the store's error says of the writing's objects, by its elements:
 * a row's under its prefix, an owned object's at its group's element, the
 * anchor's as the form says it. NO where it is of none of them. */
- (BOOL)says:(NSError *)one of:(ORMFormWriting *)w
{
	id about = [[one userInfo] objectForKey:NSValidationObjectErrorKey];
	NSString *prefix = about != nil ? [w.rowPrefixes objectForKey:[NSValue valueWithNonretainedObject:about]] : nil;
	NSString *group = nil;
	BOOL owned = NO;
	for (NSDictionary *each in w.owned) {
		if ([each objectForKey:@"object"] == about) {
			owned = YES;
			group = [each objectForKey:@"group"] ?: group;
		}
	}
	if (about != nil && about != w.object && prefix == nil && !owned) {
		return NO;
	}
	NSString *at = nil;
	if (prefix == nil && group != nil) {
		NSString *key = [[one userInfo] objectForKey:NSValidationKeyErrorKey];
		NSString *element = key != nil ? [NSString stringWithFormat:@"%@/%@", group, key] : @"";
		at = [self elementNamed:element] != nil ? element : @"";
	} else if (prefix == nil) {
		at = [self elementOfError:one];
	} else {
		ORMForm *repeat = nil;
		for (NSString *name in [self repeatNames]) {
			if ([prefix hasPrefix:[name stringByAppendingString:@"["]]) {
				repeat = [self repeatNamed:name];
			}
		}
		NSString *element = [repeat elementOfError:one];
		at = [element length] > 0 ? [prefix stringByAppendingString:element] : @"";
	}
	NSString *said = [w.problems objectForKey:at];
	NSString *message = [self messageOf:one];
	[w.problems setObject:said != nil ? [NSString stringWithFormat:@"%@ %@", said, message] : message forKey:at];
	return YES;
}

- (NSManagedObject *)save:(NSDictionary<NSString *, id> *)instance
                inContext:(NSManagedObjectContext *)context
                   saving:(BOOL (^)(NSManagedObjectContext *context, NSError **error))saving
                   errors:(NSDictionary<NSString *, NSString *> **)errors
                    error:(NSError **)error
{
	NSArray *saved = [ORMForm saveForms:@[ self ] instances:@[ instance ] inContext:context saving:saving errors:errors error:error];
	return [saved firstObject];
}

+ (NSArray<NSManagedObject *> *)saveForms:(NSArray<ORMForm *> *)forms
                                instances:(NSArray<NSDictionary *> *)instances
                                inContext:(NSManagedObjectContext *)context
                                   saving:(BOOL (^)(NSManagedObjectContext *context, NSError **error))saving
                                   errors:(NSDictionary<NSString *, NSString *> **)errors
                                    error:(NSError **)error
{
	return [self saveForms:forms instances:instances prefixes:[self errorPrefixesOf:forms after:@""] inContext:context saving:saving
	                errors:errors error:error];
}

+ (NSArray<NSManagedObject *> *)saveForms:(NSArray<ORMForm *> *)forms
                                instances:(NSArray<NSDictionary *> *)instances
                                 prefixes:(NSArray<NSString *> *)prefixes
                                inContext:(NSManagedObjectContext *)context
                                   saving:(BOOL (^)(NSManagedObjectContext *context, NSError **error))saving
                                   errors:(NSDictionary<NSString *, NSString *> **)errors
                                    error:(NSError **)error
{
	NSMutableArray<ORMFormWriting *> *writings = [NSMutableArray array];
	BOOL wrong = NO;
	for (NSUInteger i = 0; i < [forms count] && i < [instances count]; i++) {
		ORMFormWriting *w = [[forms objectAtIndex:i] writing:[instances objectAtIndex:i] inContext:context error:error];
		if (w == nil) {
			for (ORMFormWriting *each in [writings reverseObjectEnumerator]) {
				[each putBackIn:context];
			}
			return nil;
		}
		[writings addObject:w];
		wrong = wrong || [w.problems count] > 0;
	}
	NSError *failure = nil;
	if (!wrong && (saving != nil ? saving(context, &failure) : [context save:&failure])) {
		return [writings valueForKey:@"object"];
	}
	if (!wrong) {
		NSArray *each = [[failure userInfo] objectForKey:NSDetailedErrorsKey] ?: (failure != nil ? @[ failure ] : @[]);
		for (NSError *one in each) {
			BOOL said = NO;
			for (ORMFormWriting *w in writings) {
				said = said || [w.form says:one of:w];
			}
			if (!said) {
				[[writings firstObject].form addErrorsOf:one to:[writings firstObject].problems];
			}
		}
	}
	/* Refused: the objects as they were, the last written first. */
	for (ORMFormWriting *w in [writings reverseObjectEnumerator]) {
		[w putBackIn:context];
	}
	if (errors != NULL) {
		/* Each form's by its elements, its prefix before them
		 * ("NewSupplier/contact/contactName"). */
		NSMutableDictionary *problems = [NSMutableDictionary dictionary];
		for (NSUInteger i = 0; i < [writings count]; i++) {
			ORMFormWriting *w = [writings objectAtIndex:i];
			NSString *prefix = i < [prefixes count] ? [prefixes objectAtIndex:i] : @"";
			for (NSString *key in w.problems) {
				[problems setObject:[w.problems objectForKey:key] forKey:[prefix stringByAppendingString:key]];
			}
		}
		*errors = problems;
	}
	if (error != NULL) {
		*error = failure ?: ORMFormError(@"The form's values are not all of their types.");
	}
	return nil;
}


@end

@implementation NSEntityDescription (ORMForm)

/* The object of the entity whose attribute has the value. */
- (NSManagedObject *)orm_objectWhose:(NSString *)key is:(id)value inContext:(NSManagedObjectContext *)context
{
	NSFetchRequest *request = [[NSFetchRequest alloc] init];
	[request setEntity:self];
	[request setPredicate:[NSPredicate predicateWithFormat:@"%K == %@", key, value]];
	[request setFetchLimit:1];
	return [[context executeFetchRequest:request error:NULL] firstObject];
}

/* A new object's key, where it has none: a UUID's text, or one more than
 * the greatest whole number there is, as a service makes one. */
- (id)orm_newKey:(NSAttributeDescription *)key inContext:(NSManagedObjectContext *)context
{
	switch ([key attributeType]) {
	case NSStringAttributeType:
	case NSUUIDAttributeType:
		return ORMFormMadeKey(key);
	case NSInteger16AttributeType:
	case NSInteger32AttributeType:
	case NSInteger64AttributeType: {
		NSFetchRequest *request = [[NSFetchRequest alloc] init];
		[request setEntity:self];
		[request setPredicate:[NSPredicate predicateWithFormat:@"%K != nil", [key name]]];
		[request setSortDescriptors:@[ [NSSortDescriptor sortDescriptorWithKey:[key name] ascending:NO] ]];
		[request setFetchLimit:1];
		NSManagedObject *greatest = [[context executeFetchRequest:request error:NULL] firstObject];
		return [NSNumber numberWithLongLong:[[greatest valueForKey:[key name]] longLongValue] + 1];
	}
	default:
		return nil;
	}
}

@end

@implementation NSManagedObject (ORMForm)

/* The object as it was, where its save was refused: one made, gone. One
 * gone already (a new customer, with the new contact it cascades from) is
 * left so: it is no longer the context's to change. */
- (void)orm_putBackMade:(BOOL)made asWas:(NSDictionary *)before inContext:(NSManagedObjectContext *)context
{
	if ([self managedObjectContext] == nil || [self isDeleted]) {
		return;
	}
	if (made) {
		[context deleteObject:self];
		/* Gone now, its relationships' other ends too, before anything else
		 * is done with the context (a rollback). */
		[context processPendingChanges];
		return;
	}
	for (NSString *name in before) {
		id value = [before objectForKey:name];
		[self setValue:value == [NSNull null] ? nil : value forKey:name];
	}
}

@end

@implementation ORMFormWriting (ORMForm)

/* Refused: what the writing changed, as it was. */
- (void)putBackIn:(NSManagedObjectContext *)context
{
	for (NSUInteger i = [self.rowObjects count]; i > 0; i--) {
		[[self.rowObjects objectAtIndex:i - 1] orm_putBackMade:[[self.rowMade objectAtIndex:i - 1] boolValue] asWas:[self.rowBefores objectAtIndex:i - 1] inContext:context];
	}
	for (NSUInteger i = [self.owned count]; i > 0; i--) {
		NSDictionary *each = [self.owned objectAtIndex:i - 1];
		[[each objectForKey:@"object"] orm_putBackMade:[[each objectForKey:@"made"] boolValue] asWas:[each objectForKey:@"before"] inContext:context];
	}
	[self.object orm_putBackMade:self.made asWas:self.before inContext:context];
}

@end
