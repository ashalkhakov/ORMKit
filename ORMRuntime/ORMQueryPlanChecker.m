/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMQueryPlanChecker.h"
#import "ORMQueryInterpreter.h"
#import <CoreData/CoreData.h>

@implementation ORMQueryPlanChecker
{
	/* A plan's predicate, by the plan and the model it is asked in. */
	NSMapTable<ORMQueryPlan *, NSMutableDictionary *> *_predicates;
}

- (instancetype)init
{
	if ((self = [super init])) {
		_predicates = [NSMapTable strongToStrongObjectsMapTable];
	}
	return self;
}

/* The plan's condition as a predicate over the object read, in the
 * object's model, made once. */
- (NSPredicate *)predicateOf:(ORMQueryPlan *)plan model:(NSManagedObjectModel *)model
{
	NSMutableDictionary *byModel = [_predicates objectForKey:plan];
	if (byModel == nil) {
		byModel = [NSMutableDictionary dictionary];
		[_predicates setObject:byModel forKey:plan];
	}
	NSValue *key = [NSValue valueWithNonretainedObject:model];
	id predicate = [byModel objectForKey:key];
	if (predicate == nil) {
		predicate = [[[ORMQueryInterpreter alloc] initWithModel:model] predicateForPlan:plan reason:NULL]
			?: (id)[NSNull null];
		[byModel setObject:predicate forKey:key];
	}
	return predicate != [NSNull null] ? predicate : nil;
}

- (BOOL)plan:(ORMQueryPlan *)plan holdsOf:(NSManagedObject *)object
{
	NSManagedObjectModel *model = [[object entity] managedObjectModel];
	NSPredicate *predicate = [self predicateOf:plan model:model];
	ORMQueryInterpreter *interpreter = nil;
	/* With objects deleted in the context, which a predicate would
	 * count among those of a to-many still holding them: asked by the
	 * interpreter, which passes them by, where it can be. */
	if (predicate != nil && [[[object managedObjectContext] deletedObjects] count] > 0) {
		interpreter = [[ORMQueryInterpreter alloc] initWithModel:model];
		if (![interpreter asksOfOneObject:plan reason:NULL]) {
			interpreter = nil;
		}
	}
	/* No predicate (a value computed): the plan asked of the object. */
	return predicate != nil && interpreter == nil
		? [predicate evaluateWithObject:object]
		: [interpreter ?: [[ORMQueryInterpreter alloc] initWithModel:model] plan:plan holdsOf:object];
}

@end
