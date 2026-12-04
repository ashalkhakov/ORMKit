/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMQueryInterpreter.h"
#import "ORMTuple.h"
#import "ORMWindow.h"
#import "ORMCursor.h"
#import <ODataKit/ODataPropertyMapper.h>
#import <CoreData/CoreData.h>

@interface ORMQueryResult ()
@property (nonatomic, readwrite, copy) NSArray *objects;
@property (nonatomic, readwrite, copy) NSArray<NSString *> *columnTitles;
@property (nonatomic, readwrite, copy) NSArray<NSArray *> *rows;
@end

@implementation ORMQueryResult

+ (instancetype)resultWithObjects:(NSArray *)objects columnTitles:(NSArray<NSString *> *)titles rows:(NSArray<NSArray *> *)rows
{
	ORMQueryResult *result = [[self alloc] init];
	result.objects = objects;
	result.columnTitles = titles;
	result.rows = rows;
	return result;
}

@end

static NSError *
ORMInterpreterError(NSString *text)
{
	return [NSError errorWithDomain:ORMQueryPlanErrorDomain code:3 userInfo:@{ NSLocalizedDescriptionKey: text }];
}

static NSDictionary<NSString *, NSNumber *> *
ORMComparisonTypes(void)
{
	return @{ @"=": @(NSEqualToPredicateOperatorType), @"<>": @(NSNotEqualToPredicateOperatorType),
	          @"<": @(NSLessThanPredicateOperatorType), @"<=": @(NSLessThanOrEqualToPredicateOperatorType),
	          @">": @(NSGreaterThanPredicateOperatorType), @">=": @(NSGreaterThanOrEqualToPredicateOperatorType) };
}

static NSDictionary<NSString *, NSString *> *
ORMPredicateOperators(void)
{
	return @{ @"=": @"==", @"<>": @"!=", @"<": @"<", @"<=": @"<=", @">": @">", @">=": @">=" };
}

/* A predicate being made: its format, with %@ for each value, the values,
 * and whether the store can evaluate it (else each object it returns is
 * checked). */
@interface ORMPredicatePart : NSObject
@property (nonatomic, copy) NSString *format;
@property (nonatomic, copy) NSArray *arguments;
@property (nonatomic) BOOL inStore;
@end

@implementation ORMPredicatePart

+ (instancetype)format:(NSString *)format arguments:(NSArray *)arguments inStore:(BOOL)inStore
{
	ORMPredicatePart *part = [[self alloc] init];
	part.format = format;
	part.arguments = arguments ?: @[];
	part.inStore = inStore;
	return part;
}

@end

static ORMPredicatePart *
ORMJoined(NSArray<ORMPredicatePart *> *parts, NSString *connective)
{
	/* What asks nothing says nothing among others that ask something. */
	if ([connective isEqualToString:@"AND"] && [parts count] > 1) {
		NSMutableArray *asking = [NSMutableArray array];
		for (ORMPredicatePart *part in parts) {
			if (![part.format isEqualToString:@"TRUEPREDICATE"]) {
				[asking addObject:part];
			}
		}
		parts = [asking count] > 0 ? asking : @[ [parts firstObject] ];
	}
	if ([parts count] == 1) {
		return [parts firstObject];
	}
	NSMutableArray *formats = [NSMutableArray array];
	NSMutableArray *arguments = [NSMutableArray array];
	BOOL inStore = YES;
	for (ORMPredicatePart *part in parts) {
		[formats addObject:[NSString stringWithFormat:@"(%@)", part.format]];
		[arguments addObjectsFromArray:part.arguments];
		inStore = inStore && part.inStore;
	}
	return [ORMPredicatePart format:[formats componentsJoinedByString:[NSString stringWithFormat:@" %@ ", connective]]
	                      arguments:arguments inStore:inStore];
}

/* A format with its values written in, to read: strings quoted. */
static NSString *
ORMDisplay(ORMPredicatePart *part)
{
	NSMutableString *text = [NSMutableString string];
	NSArray *pieces = [part.format componentsSeparatedByString:@"%@"];
	for (NSUInteger i = 0; i < [pieces count]; i++) {
		[text appendString:[pieces objectAtIndex:i]];
		if (i < [part.arguments count]) {
			id value = [part.arguments objectAtIndex:i];
			if ([value isKindOfClass:[NSString class]]) {
				[text appendFormat:@"\"%@\"", value];
			} else if ([value isKindOfClass:[NSArray class]]) {
				NSMutableArray *items = [NSMutableArray array];
				for (id item in value) {
					[items addObject:[item isKindOfClass:[NSString class]] ? [NSString stringWithFormat:@"\"%@\"", item]
					                                                       : [item description]];
				}
				[text appendFormat:@"{%@}", [items componentsJoinedByString:@", "]];
			} else if (value == [NSNull null]) {
				[text appendString:@"nil"];
			} else {
				[text appendString:[value description]];
			}
		}
	}
	return text;
}

/* Whether the value is an object deleted in its context: one a change
 * deleted, which counts for nothing, as after the save. Until the
 * context's pending changes are processed its owners' to-manys still hold
 * it (and do after, where the rule is no action). */
static BOOL
ORMIsDeleted(id value)
{
	return [value isKindOfClass:[NSManagedObject class]] && [(NSManagedObject *)value isDeleted];
}

/* The collection without its deleted objects: itself where it has none. */
static id
ORMLive(id collection)
{
	BOOL any = NO;
	for (id member in collection) {
		if (ORMIsDeleted(member)) {
			any = YES;
			break;
		}
	}
	if (!any) {
		return collection;
	}
	id live = [collection isKindOfClass:[NSOrderedSet class]] ? [NSMutableOrderedSet orderedSet]
	          : [collection isKindOfClass:[NSArray class]]    ? [NSMutableArray array]
	                                                           : [NSMutableSet set];
	for (id member in collection) {
		if (!ORMIsDeleted(member)) {
			[live addObject:member];
		}
	}
	return live;
}

/* The objects a value holds: a collection's members, or the one object;
 * none deleted. */
static NSArray *
ORMMembers(id value)
{
	if (value == nil || value == [NSNull null] || ORMIsDeleted(value)) {
		return @[];
	}
	if ([value isKindOfClass:[NSSet class]]) {
		return [ORMLive(value) allObjects];
	}
	if ([value isKindOfClass:[NSOrderedSet class]]) {
		return [ORMLive(value) array];
	}
	if ([value isKindOfClass:[NSArray class]]) {
		return ORMLive(value);
	}
	return @[ value ];
}

static BOOL
ORMCompare(id left, NSString *comparison, id right)
{
	NSNumber *type = [ORMComparisonTypes() objectForKey:comparison ?: @""];
	if (type == nil) {
		return NO;
	}
	NSPredicate *compare = [NSComparisonPredicate
		predicateWithLeftExpression:[NSExpression expressionForConstantValue:left == [NSNull null] ? nil : left]
		            rightExpression:[NSExpression expressionForConstantValue:right == [NSNull null] ? nil : right]
		                   modifier:NSDirectPredicateModifier
		                       type:(NSPredicateOperatorType)[type unsignedIntegerValue]
		                    options:0];
	@try {
		return [compare evaluateWithObject:nil];
	} @catch (NSException *exception) {
		return NO;
	}
}

@class ORMPlanRun;

static BOOL ORMGoesOnPastACast(ORMPlanPath *path);

@interface ORMQueryInterpreter ()
- (ORMPlanRun *)runOf:(ORMQueryPlan *)plan
             bindings:(NSDictionary<NSString *, id> *)bindings
                equal:(NSArray<NSArray *> *)equalities
            inContext:(NSManagedObjectContext *)context
                reads:(NSMutableDictionary *)reads
                error:(NSError **)error;
@end

/* A plan being run: its fetch, what is checked of what the fetch returns,
 * and how far it has been read. Bound to the objects a correlated join's
 * plan names of the plan it is in. */
@interface ORMPlanRun : NSObject <ORMBatchEvaluator>
@property (nonatomic, weak) ORMQueryInterpreter *interpreter;
@property (nonatomic, strong) ORMQueryPlan *plan;
@property (nonatomic, strong) NSManagedObjectContext *context;
@property (nonatomic, copy) NSDictionary<NSString *, id> *bindings;
/* @[ their path, a value ]: what a probe asks of the objects read; with
 * an array of values, one of them. @[ their paths, tuples ]: theirs one of
 * the tuples. */
@property (nonatomic, copy) NSArray<NSArray *> *equalities;
@property (nonatomic, strong) NSEntityDescription *read;
@property (nonatomic, strong) NSPredicate *storePredicate;
@property (nonatomic, strong) ORMPredicatePart *storePart;
@property (nonatomic, copy) NSArray<ORMPlanCondition *> *checks;
@property (nonatomic, strong) ORMPredicatePart *checkPart;
@property (nonatomic, strong) NSMutableArray<NSString *> *joinLines;
@property (nonatomic, strong) NSError *error;
/* What the store answered the fetches of this run and the runs it starts
 * (its bags, its joins), by all a fetch asks: the same read wherever the
 * query has it (each bag and the rows reading the same objects) is asked
 * of the store once. Kept for one page of the query's: nil, and every
 * fetch goes to the store. */
@property (nonatomic, strong) NSMutableDictionary *reads;
/* The answers of the batch being evaluated (ORMCursor.h). */
@property (nonatomic, copy) NSDictionary<NSString *, id> *answers;
/* Lowered for one predicate, with no store: what needs one (a join) is
 * left to the checks. */
@property (nonatomic) BOOL predicateOnly;
- (BOOL)prepare;
/* The cursors reading it: its fetch, the bags read for each batch, and
 * its checks (docs/CURSORS.md). */
- (id<ORMCursor>)cursor;
/* The order its fetch reads in, and how a batch starts after the last:
 * nil where the entity read has no key. */
- (ORMSeek *)seek;
- (BOOL)rowsInOrder;
/* Up to count more objects, read through its cursor at once: those of one
 * batch, the first that keeps any, with that batch's answers kept (rows are
 * made with them); none only at the end or on an error. */
- (NSArray *)next:(NSUInteger)count;
@property (nonatomic, readonly) BOOL atEnd;
- (NSString *)programText;
/* The rows of an object the plan reads: a tuple for each way its
 * conditions are met, a value per column. */
- (NSArray<NSArray *> *)rowsOf:(id)object;
/* Whether the condition holds of the object, asked of it in memory. */
- (BOOL)holds:(ORMPlanCondition *)condition object:(id)object bindings:(NSDictionary *)bindings;
/* Whether it aggregates a bag it defines, read with each batch. */
- (BOOL)readsBags;
/* The aggregates of bags it reads. */
- (NSArray<ORMPlanValue *> *)bagValues;
/* A bag's tuples, by group, worked out elsewhere (in memory). */
- (void)keepGroups:(NSMapTable *)groups ofBag:(ORMPlanValue *)value;
/* The bag run, for the groups among those given (all, for nil): its
 * tuples by group, each once. */
- (NSMapTable *)groupsOf:(ORMPlanValue *)value among:(NSArray *)among;
/* A window value's windows made so far, by partition. */
- (NSMapTable *)windowsMadeOf:(ORMPlanValue *)value;
/* Whether it reads a bag, or a join it probes or fetches. */
- (BOOL)needsAStore;
@end

/* The plan's fetch, a batch at a time, in its order. */
@interface ORMStoreScan : NSObject <ORMCursor>
@property (nonatomic, weak) ORMPlanRun *run;
@end

/* Each variable the condition names, as many times as it names it. */
static void
ORMCountVariables(ORMPlanCondition *condition, NSCountedSet *counts)
{
	if (condition == nil) {
		return;
	}
	for (ORMPlanCondition *operand in condition.operands) {
		ORMCountVariables(operand, counts);
	}
	ORMCountVariables(condition.operand, counts);
	ORMCountVariables(condition.plan.condition, counts);
	NSMutableArray *paths = [NSMutableArray array];
	for (ORMPlanPath *path in @[ condition.path ?: (id)[NSNull null], condition.otherPath ?: (id)[NSNull null],
	                             condition.valuePath ?: (id)[NSNull null] ]) {
		if (path != (id)[NSNull null]) {
			[paths addObject:path];
		}
	}
	[paths addObjectsFromArray:[condition.left paths] ?: @[]];
	[paths addObjectsFromArray:[condition.right paths] ?: @[]];
	for (NSArray *pair in condition.pairs) {
		[paths addObjectsFromArray:pair];
	}
	for (ORMPlanPath *path in paths) {
		if (path.variable != nil) {
			[counts addObject:path.variable];
		}
	}
}

/* The exists under the condition that are semi-joins: what they bind is
 * named nowhere but in them, and listed by no column. */
static void
ORMFindSemiJoins(ORMPlanCondition *condition, NSCountedSet *all, NSSet *listed, NSHashTable *found)
{
	if (condition == nil) {
		return;
	}
	if (condition.kind == ORMPlanExists && condition.variable != nil) {
		NSSet *bound = [condition boundVariables];
		NSCountedSet *inside = [NSCountedSet set];
		ORMCountVariables(condition.operand, inside);
		BOOL semi = YES;
		for (NSString *variable in bound) {
			semi = semi && ![listed containsObject:variable] && [all countForObject:variable] == [inside countForObject:variable];
		}
		if (semi) {
			[found addObject:condition];
			return;
		}
	}
	for (ORMPlanCondition *operand in condition.operands) {
		ORMFindSemiJoins(operand, all, listed, found);
	}
	ORMFindSemiJoins(condition.operand, all, listed, found);
}

/* Whether a value is an object of the entity named, or of one under it. */
static BOOL
ORMIsOfEntity(id value, NSString *name)
{
	NSEntityDescription *entity = [value isKindOfClass:[NSManagedObject class]] ? ((NSManagedObject *)value).entity : nil;
	for (; entity != nil; entity = entity.superentity) {
		if ([entity.name isEqualToString:name]) {
			return YES;
		}
	}
	return NO;
}

/* Every exists, count and aggregate under the condition with an equality
 * on its member, by the condition. */
static void
ORMFindProbes(ORMPlanCondition *condition, NSMapTable *found)
{
	if (condition == nil) {
		return;
	}
	NSArray *probe = [condition memberProbe];
	if (probe != nil) {
		[found setObject:probe forKey:condition];
	}
	for (ORMPlanCondition *operand in condition.operands) {
		ORMFindProbes(operand, found);
	}
	ORMFindProbes(condition.operand, found);
}

/* A value as a key of a probe's index: a number by its double, so that
 * 1500 and 1500.0 meet (two decimals one double apart meet too: the
 * equality is still asked of what is found). */
static id
ORMProbeKey(id value)
{
	return [value isKindOfClass:[NSNumber class]] ? @([value doubleValue]) : value;
}

@implementation ORMPlanRun
{
	NSMutableSet<NSString *> *_subqueryVariables;
	NSUInteger _depth;
	NSUInteger _joins;
	/* Each bag's tuples by group, by "bag/group column", read whole where
	 * no batch answers them. */
	NSMutableDictionary<NSString *, NSMapTable *> *_bags;
	NSArray<ORMPlanValue *> *_bagValues;
	/* Each aggregate's value for each group, made all at once from the
	 * groups it was made of: @[ the groups, value by group ], by
	 * aggregate. */
	NSMapTable<ORMPlanValue *, NSArray *> *_aggregated;
	/* Each window value's windows, by partition, made once in the run. */
	NSMapTable<ORMPlanValue *, NSMapTable *> *_windows;
	/* The exists that bind nothing the rows or other conditions use: one
	 * member that holds is enough (a semi-join). */
	NSHashTable<ORMPlanCondition *> *_semiJoins;
	/* The conditions whose members are looked up by an equality: @[ key,
	 * value ], by condition; and each collection's index for a key, by its
	 * owner, then "key.relationship". */
	NSMapTable<ORMPlanCondition *, NSArray *> *_memberProbes;
	NSMapTable<id, NSMutableDictionary *> *_memberIndexes;
	/* The joins (matches) the checks probe. */
	NSArray<ORMPlanCondition *> *_probes;
	/* Every join of the plan, by its definition's name. */
	NSDictionary<NSString *, NSArray<ORMPlanCondition *> *> *_joinsByName;
	/* The some (or maybe) binding each variable to a member of a collection
	 * of the object read, or of another such member, by the variable. */
	NSDictionary<NSString *, ORMPlanCondition *> *_binders;
	/* For each all, whether each operand names none of the variables the
	 * operands before it bind (-operandsAloneOf:). */
	NSMapTable<ORMPlanCondition *, NSArray<NSNumber *> *> *_operandsAlone;
	id<ORMCursor> _cursor;
}

/* The joins in the condition, each once. */
- (void)collectProbes:(ORMPlanCondition *)condition into:(NSMutableArray *)probes
{
	if (condition == nil) {
		return;
	}
	if (condition.kind == ORMPlanMatches && condition.definition.name != nil
	    && ![[probes valueForKeyPath:@"definition.name"] containsObject:condition.definition.name]) {
		[probes addObject:condition];
	}
	for (ORMPlanCondition *operand in condition.operands) {
		[self collectProbes:operand into:probes];
	}
	[self collectProbes:condition.operand into:probes];
}

/* Every join in the condition, by its definition's name; and the
 * variables a some or a maybe binds to a collection's members. */
- (void)collectJoins:(ORMPlanCondition *)condition
              byName:(NSMutableDictionary<NSString *, NSMutableArray *> *)joins
             binders:(NSMutableDictionary<NSString *, ORMPlanCondition *> *)binders
{
	if (condition == nil) {
		return;
	}
	if (condition.kind == ORMPlanMatches && condition.definition.name != nil) {
		NSMutableArray *named = [joins objectForKey:condition.definition.name];
		if (named == nil) {
			named = [NSMutableArray array];
			[joins setObject:named forKey:condition.definition.name];
		}
		[named addObject:condition];
	}
	if ((condition.kind == ORMPlanExists || condition.kind == ORMPlanMaybe) && condition.variable != nil
	    && condition.path != nil) {
		[binders setObject:condition forKey:condition.variable];
	}
	for (ORMPlanCondition *operand in condition.operands) {
		[self collectJoins:operand byName:joins binders:binders];
	}
	[self collectJoins:condition.operand byName:joins binders:binders];
}

/* Whether the variable's values come of the object read alone: unbound
 * (the object), bound for the run, or a member a some or maybe binds of
 * a collection reached so. */
- (BOOL)reaches:(NSString *)variable
{
	if (variable == nil || [self.bindings objectForKey:variable] != nil) {
		return YES;
	}
	ORMPlanCondition *binder = [_binders objectForKey:variable];
	return binder != nil && ![binder.path.variable isEqual:variable] && [self reaches:binder.path.variable];
}

/* The variable's possible values for the object: the bindings, one for
 * each member it could be bound to; nil where the object does not say. */
- (NSArray<NSDictionary *> *)waysTo:(NSString *)variable object:(id)object
{
	if (variable == nil || [self.bindings objectForKey:variable] != nil) {
		return @[ self.bindings ];
	}
	ORMPlanCondition *binder = [_binders objectForKey:variable];
	NSArray *outer = binder != nil ? [self waysTo:binder.path.variable object:object] : nil;
	if (outer == nil) {
		return nil;
	}
	NSMutableArray *ways = [NSMutableArray array];
	for (NSDictionary *way in outer) {
		for (id member in ORMMembers([self valueOf:binder.path object:object bindings:way])) {
			NSMutableDictionary *inner = [NSMutableDictionary dictionaryWithDictionary:way];
			[inner setObject:member forKey:variable];
			[ways addObject:inner];
		}
	}
	return ways;
}

/* The parts of the joined objects a join's pairs are equal to. */
static NSArray<ORMPlanPath *> *
ORMPairsTheirs(ORMPlanCondition *join)
{
	NSMutableArray *theirs = [NSMutableArray array];
	for (NSArray<ORMPlanPath *> *pair in join.pairs) {
		[theirs addObject:[pair lastObject]];
	}
	return theirs;
}

/* The variable a join's pairs start from (nil: the object read), where
 * they all start from one. */
static BOOL
ORMPairsVariable(ORMPlanCondition *join, NSString **variable)
{
	NSString *found = nil;
	BOOL first = YES;
	for (NSArray<ORMPlanPath *> *pair in join.pairs) {
		NSString *each = [pair firstObject].variable;
		if (!first && !(each == found || [each isEqual:found])) {
			return NO;
		}
		found = each;
		first = NO;
	}
	*variable = found;
	return YES;
}

/* Whether a batch's objects say the join's pairs' values: they are the
 * object read's, or those of the members of its collections a some or a
 * maybe binds. Read for a batch, a join is read once for every join of
 * its definition, so each must be one: the same parts of it equal to
 * values the batch's objects say. */
- (BOOL)batches:(ORMPlanCondition *)join
{
	if ([join.pairs count] == 0) {
		return NO;
	}
	NSString *variable = nil;
	if (!ORMPairsVariable(join, &variable)) {
		return NO;
	}
	if (variable == nil) {
		return YES;
	}
	NSArray *theirs = ORMPairsTheirs(join);
	for (ORMPlanCondition *other in [_joinsByName objectForKey:join.definition.name] ?: @[ join ]) {
		NSString *otherVariable = nil;
		if (!ORMPairsVariable(other, &otherVariable) || ![self reaches:otherVariable]
		    || ![ORMPairsTheirs(other) isEqual:theirs]) {
			return NO;
		}
	}
	return YES;
}

/* The tuples of the object's values that the joins of the definition are
 * equal to, for each of their pairs' variables' possible values. */
- (NSArray *)tuplesOf:(ORMPlanCondition *)join object:(id)object
{
	NSMutableArray *tuples = [NSMutableArray array];
	for (ORMPlanCondition *each in [_joinsByName objectForKey:join.definition.name] ?: @[ join ]) {
		NSString *variable = nil;
		ORMPairsVariable(each, &variable);
		for (NSDictionary *way in [self waysTo:variable object:object] ?: @[]) {
			NSMutableArray *tuple = [NSMutableArray array];
			for (NSArray<ORMPlanPath *> *pair in each.pairs) {
				id value = [self valueOf:[pair firstObject] object:object bindings:way];
				if (value == nil || value == [NSNull null]) {
					/* Equal to none. */
					tuple = nil;
					break;
				}
				[tuple addObject:value];
			}
			if (tuple != nil) {
				[tuples addObject:tuple];
			}
		}
	}
	return tuples;
}

/* The join's objects that could match the batch's: its plan's conditions
 * that depend on nothing outside it, and its parts one of the batch's
 * tuples. What depends on each object is asked of them in -holds:. */
- (NSArray *)candidatesOf:(ORMPlanCondition *)join among:(NSArray *)tuples
{
	if ([tuples count] == 0) {
		return @[];
	}
	ORMPlanCondition *joined = join.plan.condition;
	NSArray *conjuncts = joined == nil ? @[] : (joined.kind == ORMPlanAnd ? joined.operands : @[ joined ]);
	NSMutableArray *own = [NSMutableArray array];
	for (ORMPlanCondition *conjunct in conjuncts) {
		if ([[conjunct freeVariables] count] == 0) {
			[own addObject:conjunct];
		}
	}
	ORMPlanCondition *reduced = [own count] == 0 ? nil : ([own count] == 1 ? [own firstObject] : [ORMPlanCondition all:own]);
	NSMutableArray *theirs = [NSMutableArray array];
	for (NSArray<ORMPlanPath *> *pair in join.pairs) {
		[theirs addObject:[pair lastObject]];
	}
	NSError *error = nil;
	ORMPlanRun *run = [self.interpreter runOf:[ORMQueryPlan planReading:join.plan.entityName where:reduced columns:@[]
	                                                             sorts:@[] notes:@[]]
	                                 bindings:@{} equal:@[ @[ theirs, tuples ] ] inContext:self.context reads:self.reads error:&error];
	NSMutableArray *found = [NSMutableArray array];
	while (run != nil && !run.atEnd && run.error == nil) {
		[found addObjectsFromArray:[run next:256]];
	}
	if (run == nil || run.error != nil) {
		[self fail:[NSString stringWithFormat:@"%@ could not be read: %@", join.definition.name,
		                                      (run.error ?: error).localizedDescription]];
		return nil;
	}
	return found;
}

/* The aggregates of bags in the condition, each bag and group once. */
- (void)collectBags:(ORMPlanCondition *)condition into:(NSMutableArray *)bags
{
	if (condition == nil) {
		return;
	}
	NSMutableArray *values = [NSMutableArray array];
	for (NSMutableArray *pending = [NSMutableArray arrayWithObjects:condition.left ?: [NSNull null],
	                                                                condition.right ?: [NSNull null], nil];
	     [pending count] > 0;) {
		ORMPlanValue *value = [pending lastObject];
		[pending removeLastObject];
		if ([value isKindOfClass:[ORMPlanValue class]]) {
			[values addObject:value];
			[pending addObjectsFromArray:value.operands ?: @[]];
		}
	}
	for (ORMPlanValue *value in values) {
		if (value.bag == nil) {
			continue;
		}
		BOOL known = NO;
		for (ORMPlanValue *each in bags) {
			known = known || (each.bag == value.bag && [each.groupColumn isEqualToString:value.groupColumn]);
		}
		if (!known) {
			[bags addObject:value];
		}
	}
	for (ORMPlanCondition *operand in condition.operands) {
		[self collectBags:operand into:bags];
	}
	[self collectBags:condition.operand into:bags];
}

- (ORMPlanColumn *)groupColumnOf:(ORMPlanValue *)value
{
	for (ORMPlanColumn *column in value.bag.plan.columns) {
		if ([column.nodeId isEqualToString:value.groupColumn ?: @""]) {
			return column;
		}
	}
	return nil;
}

/* Whether the bag can be run for a slice's groups: the group is reached
 * from the object read, here and in the bag. */
- (BOOL)scopes:(ORMPlanValue *)value
{
	ORMPlanColumn *group = [self groupColumnOf:value];
	return group != nil && group.path.variable == nil && value.groupPath.variable == nil;
}

static NSString *
ORMBagKey(ORMPlanValue *value)
{
	return [NSString stringWithFormat:@"%@/%@", value.bag.name, value.groupColumn];
}

- (id<ORMCursor>)cursor
{
	if (_cursor != nil || [self describing]) {
		return _cursor;
	}
	ORMStoreScan *scan = [[ORMStoreScan alloc] init];
	scan.run = self;
	id<ORMCursor> cursor = scan;
	__weak ORMPlanRun *weakSelf = self;
	for (ORMPlanValue *value in _bagValues) {
		/* For each batch, its groups' tuples; or all, once. */
		NSArray * (^scope)(ORMBatch *) = nil;
		if ([self scopes:value]) {
			scope = ^NSArray *(ORMBatch *batch) {
				ORMPlanRun *run = weakSelf;
				NSMutableOrderedSet *groups = [NSMutableOrderedSet orderedSet];
				/* A window's partition, once in a run: it is the same
				 * for every batch whose objects are of it. */
				NSMapTable *made = value.windowColumn != nil ? [run windowsMadeOf:value] : nil;
				for (id object in batch.objects) {
					id group = [run valueOf:value.groupPath object:object bindings:run.bindings];
					if (group != nil && group != [NSNull null] && [made objectForKey:group] == nil) {
						[groups addObject:group];
					}
				}
				return [groups array];
			};
		}
		cursor = [[ORMBindJoinCursor alloc] initWithInput:cursor name:ORMBagKey(value) scope:scope
		                                             read:^(NSArray *among, void (^done)(id, NSError *)) {
			                                             ORMPlanRun *run = weakSelf;
			                                             NSMapTable *groups = [run groupsOf:value among:among];
			                                             done(groups, run.error);
		                                             }];
	}
	for (ORMPlanCondition *join in _probes) {
		if (![self batches:join]) {
			continue;
		}
		/* For each batch, the joined objects with its tuples' parts. */
		cursor = [[ORMBindJoinCursor alloc] initWithInput:cursor name:join.definition.name
		                                            scope:^NSArray *(ORMBatch *batch) {
			                                            ORMPlanRun *run = weakSelf;
			                                            NSMutableOrderedSet *tuples = [NSMutableOrderedSet orderedSet];
			                                            for (id object in batch.objects) {
				                                            [tuples addObjectsFromArray:[run tuplesOf:join object:object]];
			                                            }
			                                            return [tuples array];
		                                            }
		                                             read:^(NSArray *tuples, void (^done)(id, NSError *)) {
			                                             ORMPlanRun *run = weakSelf;
			                                             NSArray *candidates = [run candidatesOf:join among:tuples];
			                                             done(candidates, run.error);
		                                             }];
	}
	_cursor = [[ORMFilterCursor alloc] initWithInput:cursor evaluator:self];
	return _cursor;
}

- (ORMSeek *)seek
{
	if (self.read == nil) {
		return nil;
	}
	NSMutableArray *sorts = [NSMutableArray array];
	for (ORMPlanSort *sort in self.plan.sorts) {
		[sorts addObject:@[ sort.path.keys, @(sort.ascending) ]];
	}
	return [ORMSeek seekWithSorts:sorts key:[self keyNames] entity:self.read];
}

/* The entity read's key, by its attributes' names. */
- (NSArray<NSString *> *)keyNames
{
	NSArray *key = [[[[ODataPropertyMapper alloc] init] keyAttributesForEntity:self.read] valueForKey:@"name"];
	return [key sortedArrayUsingSelector:@selector(compare:)];
}

/* Whether equal rows come one after another, in the order the fetch
 * reads in. */
- (BOOL)rowsInOrder
{
	ORMSeek *seek = [self seek];
	NSMutableArray *order = [NSMutableArray array];
	for (NSArray *part in seek != nil ? seek.order : @[]) {
		[order addObject:[part firstObject]];
	}
	if (seek == nil) {
		for (ORMPlanSort *sort in self.plan.sorts) {
			[order addObject:sort.path.keys];
		}
	}
	return [self.plan rowsFollowOrder:order key:seek != nil ? [self keyNames] : nil];
}

- (BOOL)readsBags
{
	return [_bagValues count] > 0;
}

- (NSArray<ORMPlanValue *> *)bagValues
{
	return _bagValues ?: @[];
}

- (void)keepGroups:(NSMapTable *)groups ofBag:(ORMPlanValue *)value
{
	if (_bags == nil) {
		_bags = [NSMutableDictionary dictionary];
	}
	[_bags setObject:groups forKey:ORMBagKey(value)];
}

- (BOOL)needsAStore
{
	return [_bagValues count] > 0 || [_probes count] > 0;
}

- (BOOL)keeps:(id)object
{
	for (ORMPlanCondition *check in self.checks) {
		if (![self holds:check object:object bindings:self.bindings] || self.error != nil) {
			return NO;
		}
	}
	return YES;
}

- (void)fail:(NSString *)text
{
	if (_error == nil) {
		_error = ORMInterpreterError(text);
	}
}

- (NSEntityDescription *)entityNamed:(NSString *)name
{
	NSEntityDescription *entity = name != nil ? [[self.interpreter.model entitiesByName] objectForKey:name] : nil;
	if (entity == nil) {
		[self fail:[NSString stringWithFormat:@"The plan reads %@, which the model has no entity of.", name]];
	}
	return entity;
}

- (BOOL)describing
{
	return self.context == nil && !self.predicateOnly;
}

#pragma mark Values

/* A constant as the attribute's type holds it. */
- (id)constant:(ORMPlanValue *)value
{
	NSString *type = value.attributeType;
	NSString *text = value.text ?: @"";
	NSScanner *scanner = [NSScanner scannerWithString:text];
	if ([type hasPrefix:@"Integer"]) {
		long long number = 0;
		if ([scanner scanLongLong:&number] && [scanner isAtEnd]) {
			return @(number);
		}
	} else if ([type isEqualToString:@"Decimal"]) {
		NSDecimal decimal;
		if ([scanner scanDecimal:&decimal] && [scanner isAtEnd]) {
			return [NSDecimalNumber decimalNumberWithDecimal:decimal];
		}
	} else if ([type isEqualToString:@"Double"] || [type isEqualToString:@"Float"]) {
		double number = 0;
		if ([scanner scanDouble:&number] && [scanner isAtEnd]) {
			return @(number);
		}
	} else if ([type isEqualToString:@"Boolean"]) {
		NSString *lower = [text lowercaseString];
		if ([@[ @"true", @"yes", @"1" ] containsObject:lower]) {
			return @YES;
		}
		if ([@[ @"false", @"no", @"0" ] containsObject:lower]) {
			return @NO;
		}
	} else if ([type isEqualToString:@"UUID"]) {
		/* An object id: "00000000-0000-4000-8000-000000000007". */
		NSUUID *uuid = [[NSUUID alloc] initWithUUIDString:text];
		if (uuid != nil) {
			return uuid;
		}
	} else if ([type isEqualToString:@"Date"]) {
		NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
		formatter.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
		formatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
		formatter.dateFormat = @"yyyy-MM-dd";
		NSDate *date = [formatter dateFromString:text];
		if (date != nil) {
			return date;
		}
	}
	return text;
}

/* The value at the path, from the object read or a variable bound. */
/* The object if it is of the entity, the members that are; nil else. */
static id
ORMAsEntity(id at, NSString *entityName)
{
	if ([at isKindOfClass:[NSManagedObject class]]) {
		NSEntityDescription *entity = [[[[at entity] managedObjectModel] entitiesByName] objectForKey:entityName ?: @""];
		return entity == nil || [[at entity] isKindOfEntity:entity] ? at : nil;
	}
	if (![at conformsToProtocol:@protocol(NSFastEnumeration)]) {
		return at;
	}
	NSMutableArray *members = [NSMutableArray array];
	for (id member in at) {
		if (ORMAsEntity(member, entityName) != nil) {
			[members addObject:member];
		}
	}
	return members;
}

- (id)valueOf:(ORMPlanPath *)path object:(id)object bindings:(NSDictionary *)bindings
{
	id base = path.variable != nil ? [bindings objectForKey:path.variable] : object;
	NSArray *keys = path.keys;
	if (base == nil || [keys count] == 0) {
		return base;
	}
	/* Step by step, as a key path, but past no deleted object: a to-one
	 * to one is nothing, a to-many is its members not deleted. As a
	 * subentity, what is not one is nothing (a fill-up's trip's end). */
	id at = base;
	for (ORMPlanStep *step in path.steps) {
		if (at == nil || ORMIsDeleted(at)) {
			return nil;
		}
		BOOL many = [at isKindOfClass:[NSSet class]] || [at isKindOfClass:[NSOrderedSet class]]
		            || [at isKindOfClass:[NSArray class]];
		at = step.key != nil ? [many ? ORMLive(at) : at valueForKey:step.key] : ORMAsEntity(many ? ORMLive(at) : at, step.entityName);
	}
	if (ORMIsDeleted(at)) {
		return nil;
	}
	BOOL many = [at isKindOfClass:[NSSet class]] || [at isKindOfClass:[NSOrderedSet class]] || [at isKindOfClass:[NSArray class]];
	return many ? ORMLive(at) : at;
}

#pragma mark Saying it to the store

/* The path in a predicate: a key path from the object fetched or a
 * subquery's variable; a variable bound outside the fetch, a value. */
- (NSString *)operand:(ORMPlanPath *)path arguments:(NSMutableArray *)arguments bound:(BOOL *)bound
{
	NSArray *keys = path.keys;
	if (bound != NULL) {
		*bound = NO;
	}
	if (path.variable != nil && [_subqueryVariables containsObject:path.variable]) {
		return [[@[ [@"$" stringByAppendingString:path.variable] ] arrayByAddingObjectsFromArray:keys]
			componentsJoinedByString:@"."];
	}
	if (path.variable != nil) {
		if (bound != NULL) {
			*bound = YES;
		}
		if ([self describing]) {
			return [[@[ path.variable ] arrayByAddingObjectsFromArray:keys] componentsJoinedByString:@"."];
		}
		if ([self.bindings objectForKey:path.variable] == nil) {
			[self fail:[NSString stringWithFormat:@"%@ is bound to nothing.", path.variable]];
			return @"nil";
		}
		[arguments addObject:[self valueOf:path object:nil bindings:self.bindings] ?: [NSNull null]];
		return @"%@";
	}
	return [keys count] > 0 ? [keys componentsJoinedByString:@"."] : @"SELF";
}

/* Whether the path goes on past a cast where a store is asked: a
 * predicate asked of objects in memory reads a subentity's keys. */
- (BOOL)pastACast:(ORMPlanPath *)path
{
	return !self.predicateOnly && ORMGoesOnPastACast(path);
}

- (ORMPredicatePart *)lower:(ORMPlanCondition *)condition
{
	switch (condition.kind) {
	case ORMPlanAnd:
	case ORMPlanOr: {
		NSMutableArray *parts = [NSMutableArray array];
		for (ORMPlanCondition *operand in condition.operands) {
			[parts addObject:[self lower:operand]];
		}
		return ORMJoined(parts, condition.kind == ORMPlanAnd ? @"AND" : @"OR");
	}
	case ORMPlanNot: {
		ORMPredicatePart *operand = [self lower:condition.operand];
		return [ORMPredicatePart format:[NSString stringWithFormat:@"NOT (%@)", operand.format] arguments:operand.arguments
		                        inStore:operand.inStore];
	}
	case ORMPlanCompare: {
		if ([condition.left usesBag] || [condition.right usesBag] || condition.left.operands != nil
		    || condition.right.operands != nil) {
			/* An aggregate of a bag, a computed value: computed on the
			 * objects fetched. */
			NSString *text = [[condition description] stringByReplacingOccurrencesOfString:@"%" withString:@"%%"];
			return [ORMPredicatePart format:text arguments:nil inStore:NO];
		}
		NSMutableArray *arguments = [NSMutableArray array];
		NSString *(^side)(ORMPlanValue *) = ^NSString *(ORMPlanValue *value) {
			if (value.path != nil) {
				return [self operand:value.path arguments:arguments bound:NULL];
			}
			[arguments addObject:[self constant:value]];
			return @"%@";
		};
		NSString *left = side(condition.left);
		NSString *right = side(condition.right);
		return [ORMPredicatePart format:[NSString stringWithFormat:@"%@ %@ %@", left,
		                                                           [ORMPredicateOperators() objectForKey:condition.comparison],
		                                                           right]
		                      arguments:arguments
		                        inStore:![self pastACast:condition.left.path] && ![self pastACast:condition.right.path]];
	}
	case ORMPlanNotNull: {
		NSMutableArray *arguments = [NSMutableArray array];
		NSString *path = [self operand:condition.path arguments:arguments bound:NULL];
		return [ORMPredicatePart format:[path stringByAppendingString:@" != nil"] arguments:arguments
		                        inStore:![self pastACast:condition.path]];
	}
	case ORMPlanExists:
	case ORMPlanCount:
	case ORMPlanAggregate:
		return [self collection:condition];
	case ORMPlanIsOf: {
		NSEntityDescription *target = [self entityNamed:condition.entityName];
		NSMutableArray *names = [NSMutableArray array];
		NSMutableArray *entities = [NSMutableArray array];
		for (NSMutableArray *pending = target != nil ? [NSMutableArray arrayWithObject:target] : [NSMutableArray array];
		     [pending count] > 0;) {
			NSEntityDescription *at = [pending objectAtIndex:0];
			[pending removeObjectAtIndex:0];
			[names addObject:at.name];
			[entities addObject:at];
			[pending addObjectsFromArray:at.subentities ?: @[]];
		}
		NSMutableArray *arguments = [NSMutableArray array];
		BOOL bound = NO;
		NSString *path = [self operand:condition.path arguments:arguments bound:&bound];
		if (bound) {
			/* An object bound outside: asked here and now. */
			if ([self describing]) {
				return [ORMPredicatePart format:[NSString stringWithFormat:@"%@ is a %@", path, condition.entityName]
				                      arguments:nil inStore:NO];
			}
			NSManagedObject *object = [arguments lastObject];
			BOOL is = [object isKindOfClass:[NSManagedObject class]] && [names containsObject:object.entity.name];
			return [ORMPredicatePart format:is ? @"TRUEPREDICATE" : @"FALSEPREDICATE" arguments:nil inStore:YES];
		}
		/* The entity itself, not its name: a SQLite store asks its entity
		 * column, in a SUBQUERY too, and cannot follow entity.name. */
		NSString *entity = [path isEqualToString:@"SELF"] ? @"entity" : [path stringByAppendingString:@".entity"];
		/* Said, the entities by name. */
		[arguments addObject:[self describing] ? names : entities];
		return [ORMPredicatePart format:[NSString stringWithFormat:@"%@ IN %%@", entity] arguments:arguments inStore:YES];
	}
	case ORMPlanSame: {
		NSMutableArray *arguments = [NSMutableArray array];
		NSString *left = [self operand:condition.path arguments:arguments bound:NULL];
		NSString *right = [self operand:condition.otherPath arguments:arguments bound:NULL];
		return [ORMPredicatePart format:[NSString stringWithFormat:@"%@ == %@", left, right] arguments:arguments
		                        inStore:![self pastACast:condition.path] && ![self pastACast:condition.otherPath]];
	}
	case ORMPlanAmong:
		return [self among:condition];
	case ORMPlanMatches:
		if (condition.boundVariable != nil) {
			/* A join that binds: optional, it asks nothing; else the
			 * objects are checked, the rows it binds found for each. */
			_joins++;
			NSString *text = [NSString stringWithFormat:@"%@ %@ in %@", condition.isOptional ? @"maybe" : @"some",
			                                            condition.boundVariable,
			                                            condition.definition.name ?: @"a join"];
			return condition.isOptional ? [ORMPredicatePart format:@"TRUEPREDICATE" arguments:nil inStore:YES]
			                            : [ORMPredicatePart format:[self describing] ? text : @"probe"
			                                             arguments:nil inStore:NO];
		}
		return [self matches:condition];
	case ORMPlanMaybe:
		/* Asks nothing: what it binds is the rows'. */
		return [ORMPredicatePart format:@"TRUEPREDICATE" arguments:nil inStore:YES];
	}
	return [ORMPredicatePart format:@"FALSEPREDICATE" arguments:nil inStore:YES];
}

/* Some, a count or an aggregate of a collection's members. A collection
 * bound outside the fetch is no subquery the SQLite store reads, and an
 * aggregate of some members none it computes: those are checked on the
 * objects fetched. */
/* Whether the path goes on past a cast: "objectType.(EntityType).factType"
 * is a property of the subentity, which a SQLite store cannot find from
 * the relationship's own entity. Asked in memory, of the object itself. */
static BOOL
ORMGoesOnPastACast(ORMPlanPath *path)
{
	BOOL cast = NO;
	for (ORMPlanStep *step in path.steps) {
		if (step.key == nil) {
			cast = YES;
		} else if (cast) {
			return YES;
		}
	}
	return NO;
}

- (ORMPredicatePart *)collection:(ORMPlanCondition *)condition
{
	NSMutableArray *arguments = [NSMutableArray array];
	BOOL bound = NO;
	NSString *collection = [self operand:condition.path arguments:arguments bound:&bound];
	if (bound && ![self describing]) {
		/* A constant collection: its text is only to read. */
		[arguments removeAllObjects];
		collection = [[@[ condition.path.variable ] arrayByAddingObjectsFromArray:condition.path.keys]
			componentsJoinedByString:@"."];
	}
	ORMPredicatePart *body = nil;
	if (condition.operand != nil) {
		[_subqueryVariables addObject:condition.variable];
		_depth++;
		body = [self lower:condition.operand];
		_depth--;
		[_subqueryVariables removeObject:condition.variable];
		[arguments addObjectsFromArray:body.arguments];
	}
	NSString *over = body != nil ? [NSString stringWithFormat:@"SUBQUERY(%@, $%@, %@)", collection, condition.variable,
	                                                          body.format]
	                             : collection;
	BOOL nested = condition.path.variable != nil && [_subqueryVariables containsObject:condition.path.variable];
	if (body == nil && ([condition.path.keys count] > 1 || nested) && condition.kind != ORMPlanAggregate) {
		/* The SQLite store counts no key path through more than one
		 * relationship ("a.b.@count"), nor one from a subquery's variable
		 * ("$x.b.@count"); a subquery over it, it does. */
		over = [NSString stringWithFormat:@"SUBQUERY(%@, $%@, TRUEPREDICATE)", collection,
		                                  condition.variable ?: [NSString stringWithFormat:@"c%lu", (unsigned long)_depth]];
	}
	BOOL inStore = !bound && (body == nil || body.inStore) && !ORMGoesOnPastACast(condition.path);
	if (condition.kind == ORMPlanAggregate) {
		NSString *function = [@{ @"sum": @"@sum", @"average": @"@avg", @"max": @"@max", @"min": @"@min" }
			objectForKey:condition.function];
		[arguments addObject:[self constant:condition.constant]];
		return [ORMPredicatePart format:[NSString stringWithFormat:@"%@.%@.%@ %@ %%@", over, function,
		                                                           [condition.valuePath.keys componentsJoinedByString:@"."],
		                                                           [ORMPredicateOperators() objectForKey:condition.comparison]]
		                      arguments:arguments inStore:inStore && body == nil];
	}
	NSString *comparison = condition.kind == ORMPlanExists ? @">" : [ORMPredicateOperators() objectForKey:condition.comparison];
	[arguments addObject:condition.kind == ORMPlanExists ? @0 : @(condition.number)];
	return [ORMPredicatePart format:[NSString stringWithFormat:@"%@.@count %@ %%@", over, comparison] arguments:arguments
	                        inStore:inStore];
}

/* Among what the trail reaches from the object read, or from an object
 * bound: from the object back along the inverses to it, which the SQLite
 * store says in SQL; else IN the trail, which it does not inside a
 * subquery. */
- (ORMPredicatePart *)among:(ORMPlanCondition *)condition
{
	NSMutableArray *arguments = [NSMutableArray array];
	BOOL bound = NO;
	NSString *path = [self operand:condition.path arguments:arguments bound:&bound];
	NSEntityDescription *at = self.read;
	if (condition.otherPath.variable != nil) {
		at = nil;
	}
	NSMutableArray *inverses = [NSMutableArray array];
	NSString *target = @"SELF";
	if (condition.otherPath != nil) {
		target = [self operand:condition.otherPath arguments:arguments bound:NULL];
	}
	BOOL back = !bound;
	/* The inverses, from where the trail starts: the entity read, or
	 * whatever the bound object's entity is. */
	if (at == nil && ![self describing]) {
		id base = [self.bindings objectForKey:condition.otherPath.variable];
		at = [base isKindOfClass:[NSManagedObject class]] ? ((NSManagedObject *)base).entity : nil;
	}
	NSUInteger toMany = 0;
	for (NSString *key in condition.trail) {
		NSRelationshipDescription *relationship = [[at relationshipsByName] objectForKey:key];
		if (relationship.inverseRelationship == nil) {
			back = NO;
			break;
		}
		[inverses insertObject:relationship.inverseRelationship.name atIndex:0];
		toMany += [relationship.inverseRelationship isToMany] ? 1 : 0;
		at = relationship.destinationEntity;
	}
	/* The SQLite store takes no ANY through more than one to-many
	 * relationship: checked on the objects fetched instead. */
	if (toMany > 1) {
		back = NO;
	}
	if (back && [inverses count] > 0) {
		return [ORMPredicatePart format:[NSString stringWithFormat:@"ANY %@.%@ == %@", path,
		                                                           [inverses componentsJoinedByString:@"."], target]
		                      arguments:arguments inStore:YES];
	}
	/* A key path IN a key path the SQLite store does not say at all: asked
	 * of the objects fetched. */
	NSString *trail = [condition.trail count] > 0 ? [condition.trail componentsJoinedByString:@"."] : @"SELF";
	return [ORMPredicatePart format:[NSString stringWithFormat:@"%@ IN %@", path, trail] arguments:arguments
	                        inStore:!bound && condition.otherPath == nil && _depth == 0 && [condition.trail count] == 0];
}

/* A join: said in the predicate where its plan is the store's entirely,
 * reads from nothing of this one, and finds few enough objects; else each
 * object is probed. */
- (ORMPredicatePart *)matches:(ORMPlanCondition *)condition
{
	if (self.predicateOnly) {
		/* Fetched or probed: no one predicate. */
		return [ORMPredicatePart format:[NSString stringWithFormat:@"probe %@", condition.definition.name ?: @"a join"]
		                      arguments:nil inStore:NO];
	}
	_joins++;
	NSString *name = condition.definition.name ?: [NSString stringWithFormat:@"join%lu", (unsigned long)_joins];
	NSMutableSet *free = [NSMutableSet setWithSet:[condition.plan.condition freeVariables] ?: [NSSet set]];
	if (condition.variable != nil) {
		[free removeObject:condition.variable];
	}
	BOOL correlated = condition.variable != nil || [free count] > 0;
	NSMutableArray *ours = [NSMutableArray array];
	NSMutableArray *ourArguments = [NSMutableArray array];
	BOOL oursBound = NO;
	for (NSArray<ORMPlanPath *> *pair in condition.pairs) {
		BOOL bound = NO;
		NSMutableArray *arguments = [NSMutableArray array];
		[ours addObject:[self operand:[pair firstObject] arguments:arguments bound:&bound]];
		[ourArguments addObject:arguments];
		oursBound = oursBound || bound;
	}
	ORMPlanRun *joined = nil;
	if (!correlated) {
		joined = [self.interpreter runOf:condition.plan bindings:@{} equal:@[] inContext:self.context reads:self.reads error:NULL];
	}
	if ([self describing]) {
		ORMPlanRun *described = joined ?: [self.interpreter runOf:condition.plan
		                                                 bindings:@{} equal:@[] inContext:nil reads:nil error:NULL];
		NSString *program = [described programText] ?: @"";
		[self.joinLines addObject:[NSString stringWithFormat:@"%@%@: %@", name,
		                                                     correlated ? [NSString stringWithFormat:@", for each (%@ is this)",
		                                                                                             condition.variable ?: @"it"]
		                                                                : @"",
		                                                     [program stringByReplacingOccurrencesOfString:@"\n"
		                                                                                        withString:@"\n  "]]];
		NSMutableArray *parts = [NSMutableArray array];
		for (NSUInteger i = 0; i < [ours count]; i++) {
			[parts addObject:[NSString stringWithFormat:@"%@ == %@.%@", [ours objectAtIndex:i], name,
			                                            [[[condition.pairs objectAtIndex:i] lastObject] description]]];
		}
		return [ORMPredicatePart format:[NSString stringWithFormat:@"%@ for one of %@", [parts componentsJoinedByString:@" AND "],
		                                                           name]
		                      arguments:nil inStore:!correlated && !oursBound && [joined.checks count] == 0];
	}
	/* Fetched once: an uncorrelated plan the store says, of few objects. */
	if (joined != nil && [joined.checks count] == 0 && !oursBound) {
		NSFetchRequest *count = [NSFetchRequest fetchRequestWithEntityName:condition.plan.entityName];
		count.predicate = joined.storePredicate;
		NSError *error = nil;
		NSUInteger found = [self.context countForFetchRequest:count error:&error];
		if (found != NSNotFound && found <= self.interpreter.joinPrefetchLimit) {
			NSArray *objects = [joined next:found + 1];
			if (joined.error != nil) {
				self.error = joined.error;
				return nil;
			}
			NSMutableArray *alternatives = [NSMutableArray array];
			for (id object in objects) {
				NSMutableArray *parts = [NSMutableArray array];
				NSMutableArray *arguments = [NSMutableArray array];
				for (NSUInteger i = 0; i < [ours count]; i++) {
					NSString *theirs = [[[[condition.pairs objectAtIndex:i] lastObject] keys] componentsJoinedByString:@"."];
					[parts addObject:[NSString stringWithFormat:@"%@ == %%@", [ours objectAtIndex:i]]];
					[arguments addObject:[object valueForKeyPath:theirs] ?: [NSNull null]];
				}
				[alternatives addObject:[ORMPredicatePart format:[parts componentsJoinedByString:@" AND "]
				                                       arguments:arguments inStore:YES]];
			}
			return [alternatives count] > 0 ? ORMJoined(alternatives, @"OR")
			                                : [ORMPredicatePart format:@"FALSEPREDICATE" arguments:nil inStore:YES];
		}
	}
	/* Probed, object by object (ORMPlanRun -holds:). */
	return [ORMPredicatePart format:[NSString stringWithFormat:@"probe %@", name] arguments:nil inStore:NO];
}

#pragma mark Checking the objects fetched

/* A value of the object read: a path's, a constant, or an aggregate of a
 * bag over the ways it holds. */
/* An aggregate of the values: count, value (the one), distinct, sum,
 * average, max, min. */
static id
ORMAggregate(NSString *function, NSArray *values)
{
	if ([function isEqualToString:@"count"]) {
		return @([values count]);
	}
	if ([function isEqualToString:@"value"]) {
		/* The one value; none where there is none, or more than one. */
		NSSet *distinct = [NSSet setWithArray:values];
		return [distinct count] == 1 ? [distinct anyObject] : nil;
	}
	if ([function isEqualToString:@"distinct"]) {
		/* How many values: a value calculation checked. */
		return @([[NSSet setWithArray:values] count]);
	}
	if ([values count] == 0) {
		return [function isEqualToString:@"sum"] ? @0 : nil;
	}
	NSString *keyPath = [@{ @"sum": @"@sum.self", @"average": @"@avg.self", @"max": @"@max.self",
	                         @"min": @"@min.self" } objectForKey:function];
	return [values valueForKeyPath:keyPath];
}

/* Whether each @[ column index, value ] is the tuple's: equal, and not
 * nothing. */
static BOOL
ORMTupleIsAlso(NSArray *tuple, NSArray<NSArray *> *also)
{
	for (NSArray *each in also) {
		NSUInteger index = [[each firstObject] unsignedIntegerValue];
		id theirs = index < [tuple count] ? [tuple objectAtIndex:index] : [NSNull null];
		if ([each lastObject] == [NSNull null] || ![theirs isEqual:[each lastObject]]) {
			return NO;
		}
	}
	return YES;
}

- (id)value:(ORMPlanValue *)value object:(id)object bindings:(NSDictionary *)bindings
{
	if (value.path != nil) {
		return [self valueOf:value.path object:object bindings:bindings];
	}
	if (value.operands != nil) {
		NSMutableArray *values = [NSMutableArray array];
		for (ORMPlanValue *operand in value.operands) {
			[values addObject:[self value:operand object:object bindings:bindings] ?: [NSNull null]];
		}
		return ORMPlanApply(value.function, values);
	}
	if (value.bag == nil) {
		return [self constant:value];
	}
	NSMapTable *groups = [self groupsOf:value];
	if (groups == nil) {
		return nil;
	}
	id group = [self valueOf:value.groupPath object:object bindings:bindings];
	NSArray *nodeIds = [value.bag.plan.columns valueForKey:@"nodeId"];
	NSUInteger column = [nodeIds indexOfObject:value.column ?: @""];
	/* For several nodes: the tuples whose other group columns are theirs. */
	NSMutableArray *also = [NSMutableArray array];
	for (NSUInteger i = 0; i < [value.alsoColumns count]; i++) {
		id wanted = [self value:[value.alsoValues objectAtIndex:i] object:object bindings:bindings] ?: [NSNull null];
		[also addObject:@[ @([nodeIds indexOfObject:[value.alsoColumns objectAtIndex:i]]), wanted ]];
	}
	/* Over a window: the group's tuples sorted by its column once, the
	 * object's answered by its value. */
	if (value.windowColumn != nil) {
		id windows = group != nil ? [[self windowsOf:value groups:groups] objectForKey:group] : nil;
		/* Within the partition, of the tuples whose other columns are the
		 * object's values. */
		if ([value.alsoColumns count] > 0) {
			NSMutableArray *values = [NSMutableArray array];
			for (ORMPlanValue *each in value.alsoValues) {
				[values addObject:[self value:each object:object bindings:bindings] ?: [NSNull null]];
			}
			windows = [windows objectForKey:[ORMTuple tupleWithValues:values]];
		}
		ORMWindow *window = windows;
		id than = [self value:value.windowValue object:object bindings:bindings];
		id otherThan = value.windowOtherValue != nil ? [self value:value.windowOtherValue object:object bindings:bindings] : nil;
		return window != nil ? [window aggregateWhereKey:value.windowComparison than:than and:value.windowOtherComparison
		                                            than:otherThan]
		                     : ORMAggregate(value.function, @[]);
	}
	/* Of one group: each group's, made once for all of them. */
	if ([also count] == 0) {
		id made = group != nil ? [[self aggregatesOf:value groups:groups column:column] objectForKey:group] : nil;
		return made != nil ? (made == [NSNull null] ? nil : made) : ORMAggregate(value.function, @[]);
	}
	NSMutableArray *values = [NSMutableArray array];
	for (NSArray *tuple in group != nil ? [groups objectForKey:group] : nil) {
		if (!ORMTupleIsAlso(tuple, also)) {
			continue;
		}
		id each = column != NSNotFound ? [tuple objectAtIndex:column] : nil;
		if (each != nil && each != [NSNull null]) {
			[values addObject:each];
		}
	}
	return ORMAggregate(value.function, values);
}

/* The windows made in this run, by partition: each made once, from the
 * first groups that have it. */
- (NSMapTable *)windowsMadeOf:(ORMPlanValue *)value
{
	if (_windows == nil) {
		_windows = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality
		                                 valueOptions:NSPointerFunctionsStrongMemory];
	}
	NSMapTable *made = [_windows objectForKey:value];
	if (made == nil) {
		made = [NSMapTable strongToStrongObjectsMapTable];
		[_windows setObject:made forKey:value];
	}
	return made;
}

/* The window of each partition, those of the groups given made. */
- (NSMapTable *)windowsOf:(ORMPlanValue *)value groups:(NSMapTable *)groups
{
	NSMapTable *made = [self windowsMadeOf:value];
	NSArray *nodeIds = [value.bag.plan.columns valueForKey:@"nodeId"];
	NSUInteger key = [nodeIds indexOfObject:value.windowColumn ?: @""];
	NSUInteger column = [nodeIds indexOfObject:value.column ?: @""];
	NSMutableArray *alsoIndexes = [NSMutableArray array];
	for (NSString *each in value.alsoColumns) {
		[alsoIndexes addObject:@([nodeIds indexOfObject:each])];
	}
	for (id group in groups) {
		if ([made objectForKey:group] == nil) {
			[made setObject:ORMWindowsOf([groups objectForKey:group], key, column != NSNotFound ? column : key, alsoIndexes,
			                             value.function, ORMWindowCompare)
			         forKey:group];
		}
	}
	return made;
}

/* The aggregate's value for each group, from the groups given: made for
 * all of them the first time it is asked of these groups. */
- (NSMapTable *)aggregatesOf:(ORMPlanValue *)value groups:(NSMapTable *)groups column:(NSUInteger)column
{
	NSArray *had = [_aggregated objectForKey:value];
	if ([had firstObject] == groups) {
		return [had lastObject];
	}
	NSMapTable *made = [NSMapTable strongToStrongObjectsMapTable];
	for (id group in groups) {
		NSMutableArray *values = [NSMutableArray array];
		for (NSArray *tuple in [groups objectForKey:group]) {
			id each = column != NSNotFound ? [tuple objectAtIndex:column] : nil;
			if (each != nil && each != [NSNull null]) {
				[values addObject:each];
			}
		}
		[made setObject:ORMAggregate(value.function, values) ?: [NSNull null] forKey:group];
	}
	if (_aggregated == nil) {
		_aggregated = [NSMapTable strongToStrongObjectsMapTable];
	}
	[_aggregated setObject:@[ groups, made ] forKey:value];
	return made;
}

/* The aggregate's bag's tuples by its group: the batch's answer; where
 * none is given, all of them, run once. */
- (NSMapTable *)groupsOf:(ORMPlanValue *)value
{
	NSString *key = ORMBagKey(value);
	NSMapTable *groups = [self.answers objectForKey:key] ?: [_bags objectForKey:key];
	if (groups == nil) {
		groups = [self groupsOf:value among:nil];
		if (groups != nil) {
			if (_bags == nil) {
				_bags = [NSMutableDictionary dictionary];
			}
			[_bags setObject:groups forKey:key];
		}
	}
	return groups;
}

/* The bag run, for the groups among those given (all, for nil): its
 * tuples by group, each once. */
- (NSMapTable *)groupsOf:(ORMPlanValue *)value among:(NSArray *)among
{
	ORMPlanColumn *group = [self groupColumnOf:value];
	NSUInteger column = [value.bag.plan.columns indexOfObject:group];
	if (group == nil || column == NSNotFound) {
		[self fail:[NSString stringWithFormat:@"%@ lists no %@.", value.bag.name, value.groupColumn]];
		return nil;
	}
	NSMapTable *groups = [NSMapTable strongToStrongObjectsMapTable];
	if (among != nil && [among count] == 0) {
		return groups;
	}
	NSError *error = nil;
	ORMPlanRun *run = [self.interpreter runOf:value.bag.plan bindings:@{}
	                                    equal:among != nil ? @[ @[ [group valuePath], among ] ] : @[]
	                                inContext:self.context reads:self.reads error:&error];
	NSMutableSet *given = [NSMutableSet set];
	while (run != nil && !run.atEnd) {
		/* Each batch's own, gone with it. */
		@autoreleasepool {
			NSArray *objects = [run next:256];
			if (run.error != nil) {
				error = run.error;
				run = nil;
				break;
			}
			for (id object in objects) {
				for (ORMTuple *tuple in [run rowsOf:object]) {
					if ([given containsObject:tuple]) {
						continue;
					}
					[given addObject:tuple];
					id each = [tuple objectAtIndex:column];
					NSMutableArray *tuples = [groups objectForKey:each];
					if (tuples == nil) {
						tuples = [NSMutableArray array];
						[groups setObject:tuples forKey:each];
					}
					[tuples addObject:tuple];
				}
			}
		}
	}
	if (run == nil) {
		[self fail:[NSString stringWithFormat:@"%@ could not be run: %@", value.bag.name, error.localizedDescription]];
		return nil;
	}
	return groups;
}

/* Whether the condition holds of the object read, the variables bound. */
/* The members a condition over a collection tries: those its equality
 * finds, where it has one, from an index of the collection made once for
 * its owner; else every one. */
- (NSArray *)membersOf:(ORMPlanCondition *)condition object:(id)object bindings:(NSDictionary *)bindings
{
	NSArray *probe = [_memberProbes objectForKey:condition];
	if (probe == nil) {
		return ORMMembers([self valueOf:condition.path object:object bindings:bindings]);
	}
	NSArray *steps = condition.path.steps;
	ORMPlanPath *to = [ORMPlanPath pathFrom:condition.path.variable steps:[steps subarrayWithRange:NSMakeRange(0, [steps count] - 1)]];
	id owner = [steps count] > 1 || condition.path.variable != nil ? [self valueOf:to object:object bindings:bindings] : object;
	id wanted = [self value:[probe objectAtIndex:1] object:object bindings:bindings];
	NSString *subtype = [probe lastObject] != [NSNull null] ? [probe lastObject] : nil;
	NSString *relationship = [(ORMPlanStep *)[steps lastObject] key];
	if (owner == nil || owner == [NSNull null] || [owner isKindOfClass:[NSSet class]] || [owner isKindOfClass:[NSArray class]]
	    || wanted == nil || wanted == [NSNull null] || relationship == nil) {
		return ORMMembers([self valueOf:condition.path object:object bindings:bindings]);
	}
	if (_memberIndexes == nil) {
		_memberIndexes = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality
		                                       valueOptions:NSPointerFunctionsStrongMemory];
	}
	NSMutableDictionary *indexes = [_memberIndexes objectForKey:owner];
	if (indexes == nil) {
		indexes = [NSMutableDictionary dictionary];
		[_memberIndexes setObject:indexes forKey:owner];
	}
	NSString *name = [NSString stringWithFormat:@"%@.%@.%@", subtype ?: @"", [probe firstObject], relationship];
	NSDictionary *index = [indexes objectForKey:name];
	if (index == nil) {
		NSMutableDictionary *made = [NSMutableDictionary dictionary];
		for (id member in ORMMembers([owner valueForKey:relationship])) {
			if (subtype != nil && !ORMIsOfEntity(member, subtype)) {
				continue;
			}
			id key = [member valueForKey:[probe firstObject]];
			if (key == nil || key == [NSNull null]) {
				continue;
			}
			NSMutableArray *same = [made objectForKey:ORMProbeKey(key)];
			if (same == nil) {
				same = [NSMutableArray array];
				[made setObject:same forKey:ORMProbeKey(key)];
			}
			[same addObject:member];
		}
		index = made;
		[indexes setObject:index forKey:name];
	}
	return [index objectForKey:ORMProbeKey(wanted)] ?: @[];
}

- (BOOL)holds:(ORMPlanCondition *)condition object:(id)object bindings:(NSDictionary *)bindings
{
	switch (condition.kind) {
	case ORMPlanAnd:
		for (ORMPlanCondition *operand in condition.operands) {
			if (![self holds:operand object:object bindings:bindings]) {
				return NO;
			}
		}
		return YES;
	case ORMPlanOr:
		for (ORMPlanCondition *operand in condition.operands) {
			if ([self holds:operand object:object bindings:bindings]) {
				return YES;
			}
		}
		return NO;
	case ORMPlanNot:
		return ![self holds:condition.operand object:object bindings:bindings];
	case ORMPlanCompare: {
		id left = [self value:condition.left object:object bindings:bindings];
		id right = [self value:condition.right object:object bindings:bindings];
		return ORMCompare(left, condition.comparison, right);
	}
	case ORMPlanNotNull: {
		id value = [self valueOf:condition.path object:object bindings:bindings];
		return value != nil && value != [NSNull null];
	}
	case ORMPlanExists:
	case ORMPlanCount:
	case ORMPlanAggregate: {
		NSMutableArray *members = [NSMutableArray array];
		for (id member in [self membersOf:condition object:object bindings:bindings]) {
			NSMutableDictionary *inner = [NSMutableDictionary dictionaryWithDictionary:bindings];
			if (condition.variable != nil) {
				[inner setObject:member forKey:condition.variable];
			}
			if (condition.operand == nil || [self holds:condition.operand object:object bindings:inner]) {
				if (condition.kind == ORMPlanExists) {
					return YES;
				}
				[members addObject:condition.kind == ORMPlanAggregate
				                       ? ([self valueOf:condition.valuePath object:object bindings:inner] ?: [NSNull null])
				                       : member];
			}
		}
		if (condition.kind == ORMPlanExists) {
			return NO;
		}
		if (condition.kind == ORMPlanCount) {
			return ORMCompare(@([members count]), condition.comparison, @(condition.number));
		}
		NSString *function = [@{ @"sum": @"@sum.self", @"average": @"@avg.self", @"max": @"@max.self",
		                         @"min": @"@min.self" } objectForKey:condition.function];
		[members removeObject:[NSNull null]];
		id aggregate = [members count] > 0 || [condition.function isEqualToString:@"sum"]
			? [members valueForKeyPath:function] : nil;
		return ORMCompare(aggregate, condition.comparison, [self constant:condition.constant]);
	}
	case ORMPlanIsOf:
		return ORMIsOfEntity([self valueOf:condition.path object:object bindings:bindings], condition.entityName);
	case ORMPlanSame: {
		id left = [self valueOf:condition.path object:object bindings:bindings];
		id right = [self valueOf:condition.otherPath object:object bindings:bindings];
		return left != nil && [left isEqual:right];
	}
	case ORMPlanAmong: {
		id base = condition.otherPath != nil ? [self valueOf:condition.otherPath object:object bindings:bindings] : object;
		NSArray *reached = base != nil ? @[ base ] : @[];
		for (NSString *key in condition.trail) {
			NSMutableArray *next = [NSMutableArray array];
			for (id at in reached) {
				[next addObjectsFromArray:ORMMembers([at valueForKey:key])];
			}
			reached = next;
		}
		id value = [self valueOf:condition.path object:object bindings:bindings];
		return value != nil && [reached containsObject:value];
	}
	case ORMPlanMaybe:
		return YES;
	case ORMPlanMatches: {
		if (condition.boundVariable != nil) {
			if (condition.isOptional) {
				return YES;
			}
			for (id member in [self membersMatching:condition object:object bindings:bindings] ?: @[]) {
				NSMutableDictionary *inner = [NSMutableDictionary dictionaryWithDictionary:bindings];
				[inner setObject:member forKey:condition.boundVariable];
				if (condition.operand == nil || [self holds:condition.operand object:object bindings:inner]) {
					return YES;
				}
			}
			return NO;
		}
		NSMutableDictionary *inner = [NSMutableDictionary dictionaryWithDictionary:bindings];
		if (condition.variable != nil && object != nil) {
			[inner setObject:object forKey:condition.variable];
		}
		NSArray *candidates = condition.definition.name != nil ? [self.answers objectForKey:condition.definition.name] : nil;
		if (candidates != nil) {
			/* Read for the batch: one with this object's parts that meets
			 * the joined plan, this object bound. */
			NSMutableArray *ours = [NSMutableArray array];
			for (NSArray<ORMPlanPath *> *pair in condition.pairs) {
				[ours addObject:[self valueOf:[pair firstObject] object:object bindings:bindings] ?: [NSNull null]];
			}
			for (id candidate in candidates) {
				BOOL equal = YES;
				for (NSUInteger i = 0; i < [ours count] && equal; i++) {
					id theirs = [self valueOf:[[condition.pairs objectAtIndex:i] lastObject] object:candidate bindings:@{}];
					equal = [[ours objectAtIndex:i] isEqual:theirs ?: [NSNull null]];
				}
				if (equal && (condition.plan.condition == nil
				              || [self holds:condition.plan.condition object:candidate bindings:inner])) {
					return YES;
				}
			}
			return NO;
		}
		/* A probe: the joined plan, its parts equal to this object's, the
		 * objects it names bound; one object found is enough. */
		NSMutableArray *equalities = [NSMutableArray array];
		for (NSArray<ORMPlanPath *> *pair in condition.pairs) {
			[equalities addObject:@[ [pair lastObject],
			                         [self valueOf:[pair firstObject] object:object bindings:bindings] ?: [NSNull null] ]];
		}
		NSError *error = nil;
		ORMPlanRun *probe = [self.interpreter runOf:condition.plan bindings:inner equal:equalities inContext:self.context reads:self.reads
		                                      error:&error];
		NSArray *found = probe != nil ? [probe next:1] : nil;
		if (probe == nil || probe.error != nil) {
			self.error = probe.error ?: error;
			return NO;
		}
		return [found count] > 0;
	}
	}
	return NO;
}

/* The objects of a join that binds whose parts are the object's: those
 * read for the batch, or found by a probe of the joined plan; nil, with the
 * error kept, where they cannot be read. */
- (NSArray *)membersMatching:(ORMPlanCondition *)condition object:(id)object bindings:(NSDictionary *)bindings
{
	NSMutableDictionary *inner = [NSMutableDictionary dictionaryWithDictionary:bindings];
	if (condition.variable != nil && object != nil) {
		[inner setObject:object forKey:condition.variable];
	}
	NSMutableArray *ours = [NSMutableArray array];
	for (NSArray<ORMPlanPath *> *pair in condition.pairs) {
		[ours addObject:[self valueOf:[pair firstObject] object:object bindings:bindings] ?: [NSNull null]];
	}
	if ([ours containsObject:[NSNull null]]) {
		/* What has no value joins nothing. */
		return @[];
	}
	NSArray *candidates = condition.definition.name != nil ? [self.answers objectForKey:condition.definition.name] : nil;
	if (candidates != nil) {
		NSMutableArray *found = [NSMutableArray array];
		for (id candidate in candidates) {
			BOOL equal = YES;
			for (NSUInteger i = 0; i < [ours count] && equal; i++) {
				id theirs = [self valueOf:[[condition.pairs objectAtIndex:i] lastObject] object:candidate bindings:@{}];
				equal = [[ours objectAtIndex:i] isEqual:theirs ?: [NSNull null]];
			}
			if (equal && (condition.plan.condition == nil || [self holds:condition.plan.condition object:candidate
			                                                    bindings:inner])) {
				[found addObject:candidate];
			}
		}
		return found;
	}
	NSMutableArray *equalities = [NSMutableArray array];
	for (NSUInteger i = 0; i < [ours count]; i++) {
		[equalities addObject:@[ [[condition.pairs objectAtIndex:i] lastObject], [ours objectAtIndex:i] ]];
	}
	NSError *error = nil;
	ORMPlanRun *probe = [self.interpreter runOf:condition.plan bindings:inner equal:equalities inContext:self.context reads:self.reads
	                                      error:&error];
	NSMutableArray *found = [NSMutableArray array];
	while (probe != nil && !probe.atEnd && probe.error == nil) {
		[found addObjectsFromArray:[probe next:256]];
	}
	if (probe == nil || probe.error != nil) {
		self.error = probe.error ?: error;
		return nil;
	}
	return found;
}

#pragma mark Rows

/* For each operand of an all: whether it names none of the variables the
 * operands before it bind (nor binds one of them again), so that its ways are the same whichever of
 * theirs it is added to. Worked out once for each all. */
- (NSArray<NSNumber *> *)operandsAloneOf:(ORMPlanCondition *)condition
{
	NSArray *alone = [_operandsAlone objectForKey:condition];
	if (alone != nil) {
		return alone;
	}
	NSMutableArray *made = [NSMutableArray array];
	NSMutableSet *bound = [NSMutableSet set];
	for (ORMPlanCondition *operand in condition.operands) {
		[made addObject:@(![[operand freeVariables] intersectsSet:bound] && ![[operand boundVariables] intersectsSet:bound])];
		[bound unionSet:[operand boundVariables]];
	}
	if (_operandsAlone == nil) {
		_operandsAlone = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality
		                                       valueOptions:NSPointerFunctionsStrongMemory];
	}
	[_operandsAlone setObject:made forKey:condition];
	return made;
}

/* The ways the condition holds of the object: the variables it binds (each
 * member that meets a some's conditions, each alternative of an or), added
 * to those bound; none when it does not hold. */
- (NSArray<NSDictionary *> *)bindingsOf:(ORMPlanCondition *)condition object:(id)object bindings:(NSDictionary *)bindings
{
	switch (condition.kind) {
	case ORMPlanAnd: {
		NSArray *ways = @[ bindings ];
		NSArray<NSNumber *> *alone = [self operandsAloneOf:condition];
		NSUInteger i = 0;
		for (ORMPlanCondition *operand in condition.operands) {
			NSMutableArray *next = [NSMutableArray array];
			if ([ways count] > 1 && [[alone objectAtIndex:i] boolValue]) {
				/* What it names none of the operands before it binds: its
				 * ways worked out once, each added to each way so far
				 * (a check of the object, once and not for every way). */
				NSArray<NSDictionary *> *own = [self bindingsOf:operand object:object bindings:bindings];
				for (NSDictionary *way in ways) {
					for (NSDictionary *each in own) {
						if ([each count] == [bindings count]) {
							[next addObject:way];
							continue;
						}
						NSMutableDictionary *both = [NSMutableDictionary dictionaryWithDictionary:way];
						for (NSString *variable in each) {
							if ([bindings objectForKey:variable] == nil) {
								[both setObject:[each objectForKey:variable] forKey:variable];
							}
						}
						[next addObject:both];
					}
				}
			} else {
				for (NSDictionary *way in ways) {
					[next addObjectsFromArray:[self bindingsOf:operand object:object bindings:way]];
				}
			}
			if ([next count] == 0) {
				return @[];
			}
			ways = next;
			i++;
		}
		return ways;
	}
	case ORMPlanOr: {
		NSMutableArray *ways = [NSMutableArray array];
		for (ORMPlanCondition *operand in condition.operands) {
			[ways addObjectsFromArray:[self bindingsOf:operand object:object bindings:bindings]];
		}
		return ways;
	}
	case ORMPlanExists: {
		/* A semi-join binds nothing: the object holds, once, where one
		 * member does. */
		if ([_semiJoins containsObject:condition]) {
			for (id member in [self membersOf:condition object:object bindings:bindings]) {
				NSMutableDictionary *inner = [NSMutableDictionary dictionaryWithDictionary:bindings];
				[inner setObject:member forKey:condition.variable];
				if (condition.operand == nil || [[self bindingsOf:condition.operand object:object bindings:inner] count] > 0) {
					return @[ bindings ];
				}
			}
			return @[];
		}
		NSMutableArray *ways = [NSMutableArray array];
		for (id member in [self membersOf:condition object:object bindings:bindings]) {
			NSMutableDictionary *inner = [NSMutableDictionary dictionaryWithDictionary:bindings];
			if (condition.variable != nil) {
				[inner setObject:member forKey:condition.variable];
			}
			if (condition.operand == nil) {
				[ways addObject:inner];
			} else {
				[ways addObjectsFromArray:[self bindingsOf:condition.operand object:object bindings:inner]];
			}
		}
		return ways;
	}
	case ORMPlanMaybe: {
		/* Each member meeting the conditions, or one way with none. */
		NSMutableArray *ways = [NSMutableArray array];
		for (id member in [self membersOf:condition object:object bindings:bindings]) {
			NSMutableDictionary *inner = [NSMutableDictionary dictionaryWithDictionary:bindings];
			[inner setObject:member forKey:condition.variable];
			if (condition.operand == nil) {
				[ways addObject:inner];
			} else {
				[ways addObjectsFromArray:[self bindingsOf:condition.operand object:object bindings:inner]];
			}
		}
		return [ways count] > 0 ? ways : @[ bindings ];
	}
	case ORMPlanMatches: {
		if (condition.boundVariable == nil) {
			return [self holds:condition object:object bindings:bindings] ? @[ bindings ] : @[];
		}
		/* Each matching object, bound, meeting what is asked of it; an
		 * optional one's: or one way with none. */
		NSMutableArray *ways = [NSMutableArray array];
		for (id member in [self membersMatching:condition object:object bindings:bindings] ?: @[]) {
			NSMutableDictionary *inner = [NSMutableDictionary dictionaryWithDictionary:bindings];
			[inner setObject:member forKey:condition.boundVariable];
			if (condition.operand == nil) {
				[ways addObject:inner];
			} else {
				[ways addObjectsFromArray:[self bindingsOf:condition.operand object:object bindings:inner]];
			}
		}
		return [ways count] > 0 || !condition.isOptional ? ways : @[ bindings ];
	}
	default:
		return [self holds:condition object:object bindings:bindings] ? @[ bindings ] : @[];
	}
}

/* The values at the path: from its variable, bound or not (none, if not),
 * or the object read; each member where it goes through a to-many, or
 * none where it reaches nothing. */
- (NSArray *)valuesAt:(ORMPlanPath *)path object:(id)object bindings:(NSDictionary *)bindings
{
	id base = path.variable != nil ? [bindings objectForKey:path.variable] : object;
	if (base == nil) {
		return @[ [NSNull null] ];
	}
	/* As a subentity, what is not one is nothing (a service's fill-up's
	 * money), as -valueOf: has it. */
	NSArray *values = @[ base ];
	for (ORMPlanStep *step in path.steps) {
		NSMutableArray *next = [NSMutableArray array];
		for (id value in values) {
			[next addObjectsFromArray:step.key != nil ? ORMMembers([value valueForKey:step.key])
			                                          : ORMMembers(ORMAsEntity(value, step.entityName))];
		}
		values = next;
	}
	return [values count] > 0 ? values : @[ [NSNull null] ];
}

- (NSArray<ORMTuple *> *)rowsOf:(id)object
{
	NSArray *ways = self.plan.condition != nil ? [self bindingsOf:self.plan.condition object:object bindings:self.bindings]
	                                           : @[ self.bindings ];
	if ([ways count] == 0) {
		/* What the store said holds and the objects do not (a nil it
		 * reads otherwise): the object's own row, unbound. */
		ways = @[ self.bindings ];
	}
	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *way in ways) {
		NSArray *tuples = @[ @[] ];
		for (ORMPlanColumn *column in self.plan.columns) {
			NSArray *values = column.value != nil
				? @[ [self value:column.value object:object bindings:way] ?: [NSNull null] ]
				: [self valuesAt:[column valuePath] object:object bindings:way];
			NSMutableArray *next = [NSMutableArray array];
			for (NSArray *tuple in tuples) {
				for (id value in values) {
					[next addObject:[tuple arrayByAddingObject:[column valueOf:value at:^id(id each, NSArray *keys) {
						return [each valueForKeyPath:[keys componentsJoinedByString:@"."]];
					}]]];
				}
			}
			tuples = next;
		}
		/* Each row a tuple, made once it has its values. */
		for (NSArray *tuple in tuples) {
			[rows addObject:[ORMTuple tupleWithValues:tuple]];
		}
	}
	return rows;
}

#pragma mark Running

- (BOOL)prepare
{
	_subqueryVariables = [NSMutableSet set];
	/* What the rows list, by variable: the columns', the sorts'. */
	NSMutableSet *listed = [NSMutableSet set];
	NSMutableArray *listedPaths = [NSMutableArray array];
	for (ORMPlanColumn *column in self.plan.columns) {
		[listedPaths addObjectsFromArray:column.path != nil ? @[ column.path ] : @[]];
		[listedPaths addObjectsFromArray:[column.value paths] ?: @[]];
	}
	for (ORMPlanSort *sort in self.plan.sorts) {
		[listedPaths addObjectsFromArray:sort.path != nil ? @[ sort.path ] : @[]];
	}
	for (ORMPlanPath *path in listedPaths) {
		if (path.variable != nil) {
			[listed addObject:path.variable];
		}
	}
	NSCountedSet *named = [NSCountedSet set];
	ORMCountVariables(self.plan.condition, named);
	_semiJoins = [NSHashTable hashTableWithOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality];
	ORMFindSemiJoins(self.plan.condition, named, listed, _semiJoins);
	_memberProbes = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality
	                                      valueOptions:NSPointerFunctionsStrongMemory];
	ORMFindProbes(self.plan.condition, _memberProbes);
	self.joinLines = [NSMutableArray array];
	self.read = [self entityNamed:self.plan.entityName];
	if (self.read == nil) {
		return NO;
	}
	NSMutableArray *inStore = [NSMutableArray array];
	NSMutableArray *checked = [NSMutableArray array];
	NSMutableArray *checkedParts = [NSMutableArray array];
	ORMPlanCondition *condition = self.plan.condition;
	NSArray *conjuncts = condition == nil ? @[] : (condition.kind == ORMPlanAnd ? condition.operands : @[ condition ]);
	for (ORMPlanCondition *conjunct in conjuncts) {
		ORMPredicatePart *part = [self lower:conjunct];
		if (self.error != nil || part == nil) {
			return NO;
		}
		if (part.inStore) {
			[inStore addObject:part];
		} else {
			[checked addObject:conjunct];
			[checkedParts addObject:part];
		}
	}
	/* What a probe asks of the objects read. */
	for (NSArray *equality in self.equalities) {
		if ([[equality firstObject] isKindOfClass:[NSArray class]]) {
			/* One of the tuples: (a == x AND b == y) OR ... */
			NSArray *paths = [equality firstObject];
			NSMutableArray *alternatives = [NSMutableArray array];
			NSMutableArray *arguments = [NSMutableArray array];
			for (NSArray *tuple in [equality lastObject]) {
				NSMutableArray *parts = [NSMutableArray array];
				for (NSUInteger i = 0; i < [paths count]; i++) {
					[parts addObject:[NSString stringWithFormat:@"%@ == %%@", [[[paths objectAtIndex:i] keys]
					                                                              componentsJoinedByString:@"."]]];
					[arguments addObject:[tuple objectAtIndex:i]];
				}
				[alternatives addObject:[NSString stringWithFormat:@"(%@)", [parts componentsJoinedByString:@" AND "]]];
			}
			[inStore addObject:[ORMPredicatePart format:[alternatives count] > 0 ? [alternatives componentsJoinedByString:@" OR "]
			                                                                     : @"FALSEPREDICATE"
			                                  arguments:arguments inStore:YES]];
			continue;
		}
		NSString *theirs = [[[equality firstObject] keys] componentsJoinedByString:@"."];
		BOOL among = [[equality lastObject] isKindOfClass:[NSArray class]];
		[inStore addObject:[ORMPredicatePart format:[NSString stringWithFormat:among ? @"%@ IN %%@" : @"%@ == %%@", theirs]
		                                  arguments:@[ [equality lastObject] ] inStore:YES]];
	}
	self.checks = checked;
	/* The bags the checks aggregate, each run for a slice's groups where
	 * the slice's objects say which they are; else once, whole. */
	NSMutableArray *bags = [NSMutableArray array];
	for (ORMPlanCondition *check in checked) {
		[self collectBags:check into:bags];
	}
	/* And those computed columns are of. */
	for (ORMPlanColumn *column in self.plan.columns) {
		if (column.value != nil) {
			[self collectBags:[ORMPlanCondition compare:column.value comparison:@"=" with:column.value] into:bags];
		}
	}
	_bagValues = bags;
	NSMutableDictionary *joins = [NSMutableDictionary dictionary];
	NSMutableDictionary *binders = [NSMutableDictionary dictionary];
	[self collectJoins:self.plan.condition byName:joins binders:binders];
	for (ORMPlanCondition *check in checked) {
		[self collectJoins:check byName:joins binders:binders];
	}
	_joinsByName = joins;
	_binders = binders;
	/* The joins the checks probe, each read for a batch where the batch's
	 * objects say the values its pairs need. */
	NSMutableArray *probed = [NSMutableArray array];
	for (ORMPlanCondition *check in checked) {
		[self collectProbes:check into:probed];
	}
	/* And the joins that bind what the rows list, wherever they are. */
	NSMutableArray *all = [NSMutableArray array];
	[self collectProbes:self.plan.condition into:all];
	for (ORMPlanCondition *join in all) {
		if (join.boundVariable != nil && ![[probed valueForKeyPath:@"definition.name"] containsObject:join.definition.name]) {
			[probed addObject:join];
		}
	}
	_probes = probed;
	for (ORMPlanCondition *join in probed) {
		[self.joinLines addObject:[self batches:join]
		                              ? [NSString stringWithFormat:@"%@: read for each batch, where its parts are the batch's; "
		                                                           @"the rest checked object by object",
		                                                           join.definition.name]
		                              : [NSString stringWithFormat:@"%@: probed object by object", join.definition.name]];
	}
	for (ORMPlanValue *value in bags) {
		ORMPlanColumn *group = [self groupColumnOf:value];
		[self.joinLines addObject:[self scopes:value]
		                              ? [NSString stringWithFormat:@"%@: run for each slice, where %@ is among the slice's %@",
		                                                           value.bag.name, [group valuePath], value.groupPath]
		                              : [NSString stringWithFormat:@"%@: run once, whole", value.bag.name]];
	}
	self.checkPart = [checkedParts count] > 0 ? ORMJoined(checkedParts, @"AND") : nil;
	self.storePart = [inStore count] > 0 ? ORMJoined(inStore, @"AND") : nil;
	if (self.storePart != nil && ![self describing]) {
		@try {
			self.storePredicate = [NSPredicate predicateWithFormat:self.storePart.format argumentArray:self.storePart.arguments];
		} @catch (NSException *exception) {
			[self fail:[NSString stringWithFormat:@"The predicate %@ is none: %@", self.storePart.format, exception.reason]];
			return NO;
		}
	}
	return YES;
}

- (BOOL)atEnd
{
	return self.cursor == nil || self.cursor.atEnd;
}

- (NSArray *)next:(NSUInteger)count
{
	/* One batch's objects, the first that keeps any: its answers are what
	 * their rows are made with, so no two batches' objects come together. */
	while (self.error == nil && ![self atEnd]) {
		NSError *error = nil;
		ORMBatch *batch = ORMNextNow(self.cursor, count, &error);
		if (batch == nil) {
			[self fail:error.localizedDescription ?: @"A fetch failed."];
			break;
		}
		self.answers = batch.answers;
		if ([batch.objects count] > 0) {
			return batch.objects;
		}
	}
	return @[];
}

- (NSString *)programText
{
	NSMutableArray *lines = [NSMutableArray arrayWithArray:self.joinLines];
	[lines addObject:self.storePart != nil ? [NSString stringWithFormat:@"fetch %@ where %@", self.plan.entityName,
	                                                                    ORMDisplay(self.storePart)]
	                                       : [@"fetch every " stringByAppendingString:self.plan.entityName]];
	if (self.checkPart != nil) {
		[lines addObject:[@"keep those where " stringByAppendingString:ORMDisplay(self.checkPart)]];
	}
	ORMSeek *seek = [self seek];
	if (seek != nil) {
		[lines addObject:[NSString stringWithFormat:@"sorted by %@; each batch after the last one's", [seek orderText]]];
	} else if ([self.plan.sorts count] > 0) {
		[lines addObject:[@"sorted by " stringByAppendingString:[[self.plan.sorts valueForKey:@"description"]
		                                                            componentsJoinedByString:@", "]]];
	}
	return [lines componentsJoinedByString:@"\n"];
}

@end

/* All a fetch asks, as text: two that say the same are answered the
 * same, while nothing is saved. */
static NSString *
ORMFetchAsked(NSFetchRequest *fetch)
{
	NSMutableArray *sorts = [NSMutableArray array];
	for (NSSortDescriptor *sort in fetch.sortDescriptors) {
		[sorts addObject:[NSString stringWithFormat:@"%@ %@", sort.key, sort.ascending ? @"up" : @"down"]];
	}
	return [NSString stringWithFormat:@"%@ where %@ by %@ from %lu, %lu", fetch.entityName,
	                                  fetch.predicate.predicateFormat ?: @"", [sorts componentsJoinedByString:@", "],
	                                  (unsigned long)fetch.fetchOffset, (unsigned long)fetch.fetchLimit];
}

@implementation ORMStoreScan
{
	NSUInteger _offset;
	BOOL _atEnd;
	ORMSeek *_seek;
	BOOL _sought;
	/* The last object's values in the seek's order; nil, read by offset. */
	NSArray *_last;
	BOOL _byOffset;
}

- (BOOL)atEnd
{
	return _atEnd;
}

- (void)next:(NSUInteger)count completion:(void (^)(ORMBatch *batch, NSError *error))completion
{
	ORMPlanRun *run = self.run;
	if (_atEnd || count == 0) {
		completion([ORMBatch batchWithObjects:@[] answers:@{}], nil);
		return;
	}
	if (!_sought) {
		_seek = [run seek];
		_sought = YES;
	}
	NSFetchRequest *fetch = [NSFetchRequest fetchRequestWithEntityName:run.plan.entityName];
	fetch.predicate = run.storePredicate;
	NSMutableArray *sorts = [NSMutableArray array];
	for (NSArray *part in _seek != nil ? _seek.order : @[]) {
		[sorts addObject:[NSSortDescriptor sortDescriptorWithKey:[[part firstObject] componentsJoinedByString:@"."]
		                                               ascending:[[part lastObject] boolValue]]];
	}
	if (_seek == nil) {
		NSMutableSet *sorted = [NSMutableSet set];
		for (ORMPlanSort *sort in run.plan.sorts) {
			NSString *key = [sort.path.keys componentsJoinedByString:@"."];
			[sorts addObject:[NSSortDescriptor sortDescriptorWithKey:key ascending:sort.ascending]];
			[sorted addObject:key];
		}
		/* Read by offset: the key last, so that objects the sorts tie on
		 * come in one order, page after page. */
		for (NSString *key in [run keyNames]) {
			if (![sorted containsObject:key]) {
				[sorts addObject:[NSSortDescriptor sortDescriptorWithKey:key ascending:YES]];
			}
		}
	}
	fetch.sortDescriptors = sorts;
	NSArray *after = _seek != nil && _last != nil && !_byOffset ? [_seek after:_last] : nil;
	if (_last != nil && after == nil) {
		/* A value of the last is nil: read on by offset. */
		_byOffset = YES;
	}
	if (after != nil) {
		/* After the last one read: (a > x) or (a = x and b > y) ... */
		NSMutableArray *alternatives = [NSMutableArray array];
		for (NSArray *all in after) {
			NSMutableArray *parts = [NSMutableArray array];
			for (NSArray *part in all) {
				NSString *op = [[part objectAtIndex:1] isEqualToString:@"="] ? @"==" : [part objectAtIndex:1];
				NSString *key = [[part firstObject] componentsJoinedByString:@"."];
				/* Is, or is not, nothing. */
				[parts addObject:[part lastObject] == [NSNull null]
				                     ? [NSPredicate predicateWithFormat:[NSString stringWithFormat:@"%%K %@ nil", op], key]
				                     : [NSPredicate predicateWithFormat:[NSString stringWithFormat:@"%%K %@ %%@", op], key,
				                                                        [part lastObject]]];
			}
			[alternatives addObject:[NSCompoundPredicate andPredicateWithSubpredicates:parts]];
		}
		NSPredicate *seek = [NSCompoundPredicate orPredicateWithSubpredicates:alternatives];
		fetch.predicate = run.storePredicate != nil
			? [NSCompoundPredicate andPredicateWithSubpredicates:@[ run.storePredicate, seek ]] : seek;
	} else {
		fetch.fetchOffset = _offset;
	}
	fetch.fetchLimit = count;
	NSString *asked = run.reads != nil ? ORMFetchAsked(fetch) : nil;
	NSArray *objects = asked != nil ? [run.reads objectForKey:asked] : nil;
	if (objects == nil) {
		NSError *error = nil;
		objects = [run.context executeFetchRequest:fetch error:&error];
		if (objects == nil) {
			completion(nil, error ?: ORMInterpreterError(@"A fetch failed."));
			return;
		}
		if (asked != nil) {
			[run.reads setObject:objects forKey:asked];
		}
	}
	_offset += [objects count];
	_atEnd = [objects count] < count;
	if (_seek != nil && [objects count] > 0) {
		NSMutableArray *last = [NSMutableArray array];
		for (NSArray *part in _seek.order) {
			[last addObject:[[objects lastObject] valueForKeyPath:[[part firstObject] componentsJoinedByString:@"."]]
			                    ?: [NSNull null]];
		}
		_last = last;
	}
	completion([ORMBatch batchWithObjects:objects answers:@{}], nil);
}

@end

#pragma mark The cursor

@interface ORMQueryCursor ()
@property (nonatomic, strong) ORMPlanRun *run;
@property (nonatomic, strong) ORMPageReader *reader;
/* A union's: a cursor of each variant, read one after another, the rows
 * given so far, none given twice. */
@property (nonatomic, copy) NSArray<ORMQueryCursor *> *variants;
@property (nonatomic) NSUInteger variant;
@property (nonatomic, strong) NSMutableSet *given;
@property (nonatomic, copy) NSArray<NSString *> *titles;
/* A sorted union's: the order its variants' rows are merged in, each
 * variant's rows read and not yet given, and the objects read since the
 * last page. */
@property (nonatomic, copy) NSArray<NSArray *> *sortColumns;
@property (nonatomic, strong) NSArray<NSMutableArray *> *pending;
@property (nonatomic, strong) NSMutableOrderedSet *pendingObjects;
/* A union under a maybe's (-[ORMQueryPlan outerColumns]): its rows with
 * none of those held, the other columns of those with some, and whether
 * the held ones still needed are given. Sorted, all its rows, and how many
 * are given. */
@property (nonatomic, copy) NSIndexSet *outerColumns;
@property (nonatomic, strong) NSMutableArray<NSArray *> *held;
@property (nonatomic, strong) NSMutableSet *heldKeys;
@property (nonatomic, strong) NSMutableSet *reached;
@property (nonatomic) BOOL flushed;
@property (nonatomic, strong) NSArray<NSArray *> *drained;
@property (nonatomic, strong) NSArray *drainedObjects;
@property (nonatomic) NSUInteger taken;
@end

/* Whether the row has none at each of the columns. */
static BOOL
ORMRowHasNoneAt(NSArray *row, NSIndexSet *columns)
{
	for (NSUInteger i = [columns firstIndex]; i != NSNotFound; i = [columns indexGreaterThanIndex:i]) {
		if (i < [row count] && [row objectAtIndex:i] != [NSNull null]) {
			return NO;
		}
	}
	return YES;
}

/* The row's values but those at the columns. */
static NSArray *
ORMRowWithout(NSArray *row, NSIndexSet *columns)
{
	NSMutableArray *rest = [NSMutableArray array];
	for (NSUInteger i = 0; i < [row count]; i++) {
		if (![columns containsIndex:i]) {
			[rest addObject:[row objectAtIndex:i]];
		}
	}
	return rest;
}

/* A union under a maybe's rows, all of them: those with none at the outer
 * columns only where no row with the other columns the same has some. */
/* Two rows in the order given as the context (ORMCompareRowsBy). */
static NSInteger
ORMCompareRowsInOrder(id a, id b, void *context)
{
	return ORMCompareRowsBy(a, b, (__bridge NSArray *)context);
}

static NSArray<NSArray *> *
ORMOuterRows(NSArray<NSArray *> *rows, NSIndexSet *outer)
{
	NSMutableSet *reached = [NSMutableSet set];
	for (NSArray *row in rows) {
		if (!ORMRowHasNoneAt(row, outer)) {
			[reached addObject:ORMRowWithout(row, outer)];
		}
	}
	NSMutableArray *kept = [NSMutableArray array];
	for (NSArray *row in rows) {
		if (!ORMRowHasNoneAt(row, outer) || ![reached containsObject:ORMRowWithout(row, outer)]) {
			[kept addObject:row];
		}
	}
	return kept;
}

@implementation ORMQueryCursor

/* Whether a union gives the row now: not given before; under a maybe, one
 * with none at the outer columns held till its variants are read. */
- (BOOL)admits:(NSArray *)row
{
	if (self.outerColumns != nil) {
		NSArray *key = ORMRowWithout(row, self.outerColumns);
		if (ORMRowHasNoneAt(row, self.outerColumns)) {
			if (![self.reached containsObject:key] && ![self.heldKeys containsObject:key]) {
				[self.heldKeys addObject:key];
				[self.held addObject:row];
			}
			return NO;
		}
		[self.reached addObject:key];
	}
	if ([self.given containsObject:row]) {
		return NO;
	}
	[self.given addObject:row];
	return YES;
}

/* The rows held that no row with some reached, once its variants are read. */
- (NSArray<NSArray *> *)flushHeld
{
	NSMutableArray *rows = [NSMutableArray array];
	for (NSArray *row in self.held) {
		if (![self.reached containsObject:ORMRowWithout(row, self.outerColumns)] && ![self.given containsObject:row]) {
			[self.given addObject:row];
			[rows addObject:row];
		}
	}
	[self.held removeAllObjects];
	self.flushed = YES;
	return rows;
}

/* Whether each variant is read to its end, the one being read moved on. */
- (BOOL)variantsDone
{
	while (self.variant < [self.variants count] && [[self.variants objectAtIndex:self.variant] atEnd]) {
		self.variant++;
	}
	return self.variant >= [self.variants count];
}

- (BOOL)atEnd
{
	if (self.variants != nil && self.outerColumns != nil && [self.sortColumns count] > 0) {
		return self.drained != nil && self.taken >= [self.drained count];
	}
	if (self.variants != nil && [self.sortColumns count] > 0) {
		for (NSUInteger i = 0; i < [self.variants count]; i++) {
			if ([[self.pending objectAtIndex:i] count] > 0 || ![[self.variants objectAtIndex:i] atEnd]) {
				return NO;
			}
		}
		return YES;
	}
	if (self.variants != nil) {
		return [self variantsDone] && (self.outerColumns == nil || self.flushed);
	}
	return self.reader != nil ? self.reader.atEnd : self.run.atEnd;
}

/* A union's next page: its variants' next, in turn, the rows given before
 * left out. */
- (ORMQueryResult *)nextVariantPage:(NSUInteger)size error:(NSError **)error
{
	if ([self.sortColumns count] > 0 && self.outerColumns != nil) {
		return [self nextDrainedPage:size error:error];
	}
	if ([self.sortColumns count] > 0) {
		return [self nextSortedVariantPage:size error:error];
	}
	while (![self variantsDone]) {
		ORMQueryResult *page = [[self.variants objectAtIndex:self.variant] nextPage:size error:error];
		if (page == nil) {
			return nil;
		}
		NSMutableArray *rows = [NSMutableArray array];
		for (NSArray *row in page.rows) {
			if ([self admits:row]) {
				[rows addObject:row];
			}
		}
		if ([page.objects count] > 0 || [rows count] > 0) {
			return [ORMQueryResult resultWithObjects:page.objects columnTitles:self.titles rows:rows];
		}
	}
	NSArray *rows = self.outerColumns != nil && !self.flushed ? [self flushHeld] : @[];
	return [ORMQueryResult resultWithObjects:@[] columnTitles:self.titles rows:rows];
}

/* A sorted union under a maybe's next page: its rows all read first (a
 * row held may be given only at the end), sorted, a page at a time. */
- (ORMQueryResult *)nextDrainedPage:(NSUInteger)size error:(NSError **)error
{
	if (self.drained == nil) {
		NSMutableArray *rows = [NSMutableArray array];
		NSMutableOrderedSet *objects = [NSMutableOrderedSet orderedSet];
		while (![self variantsDone]) {
			ORMQueryResult *page = [[self.variants objectAtIndex:self.variant] nextPage:256 error:error];
			if (page == nil) {
				return nil;
			}
			[objects addObjectsFromArray:page.objects];
			for (NSArray *row in page.rows) {
				if ([self admits:row]) {
					[rows addObject:row];
				}
			}
		}
		[rows addObjectsFromArray:[self flushHeld]];
		NSArray *order = self.sortColumns;
		self.drained = [rows sortedArrayUsingFunction:ORMCompareRowsInOrder context:(__bridge void *)order];
		self.drainedObjects = [objects array];
		self.taken = 0;
	}
	NSUInteger end = MIN(self.taken + MAX(size, (NSUInteger)1), [self.drained count]);
	NSArray *rows = [self.drained subarrayWithRange:NSMakeRange(self.taken, end - self.taken)];
	NSArray *objects = self.taken == 0 ? self.drainedObjects : @[];
	self.taken = end;
	return [ORMQueryResult resultWithObjects:objects columnTitles:self.titles rows:rows];
}

/* A sorted union's next page: its variants' rows merged, each variant's
 * in the union's order already, the least first, none twice; a variant
 * read a page at a time, as its rows are taken. */
- (ORMQueryResult *)nextSortedVariantPage:(NSUInteger)size error:(NSError **)error
{
	size = MAX(size, (NSUInteger)1);
	NSMutableArray *rows = [NSMutableArray array];
	while ([rows count] < size) {
		NSArray *least = nil;
		NSMutableArray *from = nil;
		for (NSUInteger i = 0; i < [self.variants count]; i++) {
			NSMutableArray *waiting = [self.pending objectAtIndex:i];
			ORMQueryCursor *variant = [self.variants objectAtIndex:i];
			while ([waiting count] == 0 && ![variant atEnd]) {
				ORMQueryResult *page = [variant nextPage:size error:error];
				if (page == nil) {
					return nil;
				}
				[self.pendingObjects addObjectsFromArray:page.objects];
				[waiting addObjectsFromArray:page.rows];
			}
			NSArray *head = [waiting firstObject];
			if (head != nil && (least == nil || ORMCompareRowsBy(head, least, self.sortColumns) == NSOrderedAscending)) {
				least = head;
				from = waiting;
			}
		}
		if (least == nil) {
			break;
		}
		[from removeObjectAtIndex:0];
		if (![self.given containsObject:least]) {
			[self.given addObject:least];
			[rows addObject:least];
		}
	}
	NSArray *objects = [self.pendingObjects array];
	[self.pendingObjects removeAllObjects];
	return [ORMQueryResult resultWithObjects:objects columnTitles:self.titles rows:rows];
}

- (ORMQueryResult *)nextPage:(NSUInteger)size error:(NSError **)error
{
	if (self.variants != nil) {
		return [self nextVariantPage:size error:error];
	}
	/* What the last page read may have changed since. */
	[self.run.reads removeAllObjects];
	if (self.reader == nil) {
		self.reader = [[ORMPageReader alloc] initWithInput:[self.run cursor] evaluator:self.run
		                                      columnTitles:[self.run.plan.columns valueForKey:@"title"]];
		self.reader.objectsApart = [self.run.plan listsTheObjectRead];
		self.reader.rowsInOrder = [self.run rowsInOrder];
		self.reader.sortColumns = [self.run.plan rowSortColumns];
	}
	__block ORMQueryResult *page = nil;
	__block NSError *failed = nil;
	__block BOOL answered = NO;
	[self.reader nextPage:size completion:^(ORMQueryResult *result, NSError *why) {
		page = result;
		failed = why;
		answered = YES;
	}];
	if (!answered) {
		failed = ORMInterpreterError(@"The store answered later than it was asked.");
	}
	if (page == nil || self.run.error != nil) {
		if (error != NULL) {
			*error = self.run.error ?: failed;
		}
		return nil;
	}
	return page;
}

@end

#pragma mark The interpreter

@implementation ORMQueryInterpreter

- (instancetype)initWithModel:(NSManagedObjectModel *)model
{
	if ((self = [super init])) {
		_model = model;
		_joinPrefetchLimit = 1000;
	}
	return self;
}

- (ORMPlanRun *)runOf:(ORMQueryPlan *)plan
             bindings:(NSDictionary<NSString *, id> *)bindings
                equal:(NSArray<NSArray *> *)equalities
            inContext:(NSManagedObjectContext *)context
                reads:(NSMutableDictionary *)reads
                error:(NSError **)error
{
	ORMPlanRun *run = [[ORMPlanRun alloc] init];
	run.interpreter = self;
	run.reads = reads;
	run.plan = plan;
	run.context = context;
	run.bindings = bindings ?: @{};
	run.equalities = equalities ?: @[];
	if (![run prepare]) {
		if (error != NULL) {
			*error = run.error ?: ORMInterpreterError(@"The plan could not be run.");
		}
		return nil;
	}
	return run;
}

/* NO, and why, for a plan whose parameters are not given their values. */
static BOOL
ORMHasNoParameters(ORMQueryPlan *plan, NSError **error)
{
	NSArray *names = [plan parameterNames];
	if ([names count] > 0 && error != NULL) {
		*error = ORMInterpreterError([NSString stringWithFormat:@"The plan takes %@: bind them first (-planBinding:error:).",
		                                                        [names componentsJoinedByString:@", "]]);
	}
	return [names count] == 0;
}

- (ORMQueryCursor *)cursorForPlan:(ORMQueryPlan *)plan inContext:(NSManagedObjectContext *)context error:(NSError **)error
{
	if (!ORMHasNoParameters(plan, error)) {
		return nil;
	}
	/* A union: its variants read in turn. */
	if ([plan.variants count] > 0) {
		NSMutableArray *cursors = [NSMutableArray array];
		for (ORMQueryPlan *variant in plan.variants) {
			ORMQueryCursor *each = [self cursorForPlan:variant inContext:context error:error];
			if (each == nil) {
				return nil;
			}
			[cursors addObject:each];
		}
		ORMQueryCursor *cursor = [[ORMQueryCursor alloc] init];
		cursor.variants = cursors;
		cursor.given = [NSMutableSet set];
		cursor.titles = [plan.columns valueForKey:@"title"];
		cursor.sortColumns = [plan rowSortColumns];
		NSMutableArray *pending = [NSMutableArray array];
		for (NSUInteger i = 0; i < [cursors count]; i++) {
			[pending addObject:[NSMutableArray array]];
		}
		cursor.pending = pending;
		cursor.pendingObjects = [NSMutableOrderedSet orderedSet];
		if ([plan.outerColumns count] > 0) {
			cursor.outerColumns = plan.outerColumns;
			cursor.held = [NSMutableArray array];
			cursor.heldKeys = [NSMutableSet set];
			cursor.reached = [NSMutableSet set];
		}
		return cursor;
	}
	ORMPlanRun *run = [self runOf:plan bindings:@{} equal:@[] inContext:context reads:[NSMutableDictionary dictionary]
	                        error:error];
	if (run == nil) {
		return nil;
	}
	ORMQueryCursor *cursor = [[ORMQueryCursor alloc] init];
	cursor.run = run;
	return cursor;
}

- (ORMQueryResult *)executePlan:(ORMQueryPlan *)plan inContext:(NSManagedObjectContext *)context error:(NSError **)error
{
	ORMQueryCursor *cursor = [self cursorForPlan:plan inContext:context error:error];
	if (cursor == nil) {
		return nil;
	}
	NSMutableArray *objects = [NSMutableArray array];
	NSMutableArray *rows = [NSMutableArray array];
	/* What a page makes on the way to its rows goes with it, each page: on
	 * GNUstep nothing else lets it go until the caller's pool does. */
	NSError *failed = nil;
	BOOL more = YES;
	while (more && ![cursor atEnd]) {
		@autoreleasepool {
			ORMQueryResult *page = [cursor nextPage:256 error:&failed];
			more = page != nil && [page.objects count] > 0;
			[objects addObjectsFromArray:page.objects ?: @[]];
			[rows addObjectsFromArray:page.rows ?: @[]];
		}
	}
	if (failed != nil) {
		if (error != NULL) {
			*error = failed;
		}
		return nil;
	}
	ORMQueryResult *result = [[ORMQueryResult alloc] init];
	/* A union's objects once each, as its variants met them. */
	result.objects = [plan.variants count] > 0 ? [[NSOrderedSet orderedSetWithArray:objects] array] : objects;
	result.columnTitles = [plan.columns valueForKey:@"title"];
	result.rows = rows;
	return result;
}

- (ORMQueryResult *)executePlan:(ORMQueryPlan *)plan
                      ofObjects:(NSArray<NSManagedObject *> *)objects
                      inContext:(NSManagedObjectContext *)context
                          error:(NSError **)error
{
	if (!ORMHasNoParameters(plan, error)) {
		return nil;
	}
	/* A union: each variant asked of the objects, its rows together, none
	 * twice; the objects any keeps, in the objects' order. */
	if ([plan.variants count] > 0) {
		NSMutableSet *held = [NSMutableSet set];
		NSMutableOrderedSet *rows = [NSMutableOrderedSet orderedSet];
		for (ORMQueryPlan *variant in plan.variants) {
			ORMQueryResult *each = [self executePlan:variant ofObjects:objects inContext:context error:error];
			if (each == nil) {
				return nil;
			}
			[held addObjectsFromArray:each.objects];
			[rows addObjectsFromArray:each.rows];
		}
		NSMutableArray *kept = [NSMutableArray array];
		for (NSManagedObject *object in objects) {
			if ([held containsObject:object]) {
				[kept addObject:object];
			}
		}
		NSArray *together = [plan.outerColumns count] > 0 ? ORMOuterRows([rows array], plan.outerColumns) : [rows array];
		return [ORMQueryResult resultWithObjects:kept columnTitles:[plan.columns valueForKey:@"title"] rows:together];
	}
	ORMPlanRun *run = [self runOf:plan bindings:@{} equal:@[] inContext:context reads:[NSMutableDictionary dictionary]
	                        error:error];
	if (run == nil) {
		return nil;
	}
	/* A bag of the object read: its plan asked of the same objects, its
	 * tuples by each one. A window's, its partitions of the objects read
	 * from the context (with what it has not saved), as a batch reads
	 * them. Another is read from the store. */
	for (ORMPlanValue *value in [run bagValues]) {
		if (value.windowColumn != nil) {
			NSMutableOrderedSet *partitions = [NSMutableOrderedSet orderedSet];
			for (NSManagedObject *object in objects) {
				id group = [[object entity] isKindOfEntity:run.read] ? [run valueOf:value.groupPath object:object bindings:run.bindings] : nil;
				if (group != nil && group != [NSNull null]) {
					[partitions addObject:group];
				}
			}
			NSMapTable *groups = [run groupsOf:value among:[partitions array]];
			if (groups == nil) {
				if (error != NULL) {
					*error = run.error;
				}
				return nil;
			}
			[run keepGroups:groups ofBag:value];
			continue;
		}
		if (![plan bagIsOfTheObjectRead:value]) {
			if (error != NULL) {
				*error = ORMInterpreterError(@"The plan aggregates a set it defines, which is read from the store, not "
				                             @"asked of objects in memory.");
			}
			return nil;
		}
		ORMQueryResult *bag = [self executePlan:value.bag.plan ofObjects:objects inContext:context error:error];
		if (bag == nil) {
			return nil;
		}
		NSUInteger column = [[value.bag.plan.columns valueForKey:@"nodeId"] indexOfObject:value.groupColumn ?: @""];
		NSMapTable *groups = [NSMapTable strongToStrongObjectsMapTable];
		NSMutableSet *given = [NSMutableSet set];
		for (ORMTuple *tuple in bag.rows) {
			if ([given containsObject:tuple] || column >= [tuple count]) {
				continue;
			}
			[given addObject:tuple];
			id each = [tuple objectAtIndex:column];
			NSMutableArray *tuples = [groups objectForKey:each];
			if (tuples == nil) {
				tuples = [NSMutableArray array];
				[groups setObject:tuples forKey:each];
			}
			[tuples addObject:tuple];
		}
		[run keepGroups:groups ofBag:value];
	}
	NSMutableArray *kept = [NSMutableArray array];
	NSMutableArray *rows = [NSMutableArray array];
	for (NSManagedObject *object in objects) {
		if (![[object entity] isKindOfEntity:run.read]) {
			continue;
		}
		/* Each object's own, gone with it; the run's error kept by the run. */
		@autoreleasepool {
			BOOL holds = plan.condition == nil || [run holds:plan.condition object:object bindings:run.bindings];
			if (run.error != nil) {
				break;
			}
			if (holds) {
				[kept addObject:object];
				[rows addObjectsFromArray:[run rowsOf:object]];
			}
		}
	}
	if (run.error != nil) {
		if (error != NULL) {
			*error = run.error;
		}
		return nil;
	}
	return [ORMQueryResult resultWithObjects:kept columnTitles:[plan.columns valueForKey:@"title"] rows:rows];
}

- (NSString *)programForPlan:(ORMQueryPlan *)plan error:(NSError **)error
{
	if ([plan.variants count] > 0) {
		NSMutableArray *programs = [NSMutableArray array];
		for (ORMQueryPlan *variant in plan.variants) {
			NSString *program = [self programForPlan:variant error:error];
			if (program == nil) {
				return nil;
			}
			[programs addObject:program];
		}
		return [programs componentsJoinedByString:@"\nand\n"];
	}
	ORMPlanRun *run = [self runOf:plan bindings:@{} equal:@[] inContext:nil reads:nil error:error];
	return run != nil ? [run programText] : nil;
}

/* A value as the predicate language writes it. */
static NSString *
ORMPredicateLiteral(id value)
{
	if (value == nil || value == [NSNull null]) {
		return @"nil";
	}
	if ([value isKindOfClass:[NSString class]]) {
		NSString *escaped = [[value stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"]
			stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""];
		return [NSString stringWithFormat:@"\"%@\"", escaped];
	}
	if ([value isKindOfClass:[NSDate class]]) {
		return [NSString stringWithFormat:@"CAST(%.17g, \"NSDate\")", [(NSDate *)value timeIntervalSinceReferenceDate]];
	}
	if ([value isKindOfClass:[NSNumber class]] && strcmp([(NSNumber *)value objCType], @encode(BOOL)) == 0
	    && ![value isKindOfClass:[NSDecimalNumber class]]) {
		return [value boolValue] ? @"YES" : @"NO";
	}
	if ([value isKindOfClass:[NSArray class]]) {
		NSMutableArray *items = [NSMutableArray array];
		for (id item in value) {
			[items addObject:ORMPredicateLiteral(item)];
		}
		return [NSString stringWithFormat:@"{%@}", [items componentsJoinedByString:@", "]];
	}
	return [value description];
}

- (NSString *)predicateTextForPlan:(ORMQueryPlan *)plan reason:(NSString **)reason
{
	ORMPlanRun *run = [[ORMPlanRun alloc] init];
	run.interpreter = self;
	run.plan = plan;
	run.bindings = @{};
	run.equalities = @[];
	run.predicateOnly = YES;
	if (![run prepare] || [run.checks count] > 0) {
		if (reason != NULL) {
			*reason = run.error != nil ? [run.error localizedDescription]
			                           : [NSString stringWithFormat:@"it asks what one predicate cannot say: %@",
			                                                        [run.checkPart format] ?: @"?"];
		}
		return nil;
	}
	if (run.storePart == nil) {
		return @"TRUEPREDICATE";
	}
	/* Each %@ its argument, written; %% a percent sign. */
	NSString *format = run.storePart.format;
	NSArray *arguments = run.storePart.arguments;
	NSMutableString *text = [NSMutableString string];
	NSUInteger next = 0;
	for (NSUInteger i = 0; i < [format length]; i++) {
		unichar c = [format characterAtIndex:i];
		if (c == '%' && i + 1 < [format length]) {
			unichar d = [format characterAtIndex:i + 1];
			if (d == '@') {
				[text appendString:ORMPredicateLiteral(next < [arguments count] ? [arguments objectAtIndex:next] : nil)];
				next++;
				i++;
				continue;
			}
			if (d == '%') {
				[text appendString:@"%"];
				i++;
				continue;
			}
		}
		[text appendFormat:@"%C", c];
	}
	return text;
}

/* A run of the plan as one object is asked it: prepared, nothing fetched;
 * nil, and why, where a bag or a join needs a store. */
- (ORMPlanRun *)runAskingOneObject:(ORMQueryPlan *)plan reason:(NSString **)reason
{
	ORMPlanRun *run = [[ORMPlanRun alloc] init];
	run.interpreter = self;
	run.plan = plan;
	run.bindings = @{};
	run.equalities = @[];
	run.predicateOnly = YES;
	NSString *why = nil;
	if (![run prepare]) {
		why = [run.error localizedDescription] ?: @"it cannot be planned";
	} else if ([run needsAStore]) {
		why = @"it reads a bag or a join, which one object cannot be asked without a store";
	}
	if (why != nil && reason != NULL) {
		*reason = why;
	}
	return why == nil ? run : nil;
}

- (BOOL)asksOfOneObject:(ORMQueryPlan *)plan reason:(NSString **)reason
{
	/* A union (docs/QUERIES.md, Alternatives that list one node): where
	 * each variant is. */
	for (ORMQueryPlan *variant in plan.variants) {
		if (![self asksOfOneObject:variant reason:reason]) {
			return NO;
		}
	}
	return [plan.variants count] > 0 || [self runAskingOneObject:plan reason:reason] != nil;
}

- (BOOL)plan:(ORMQueryPlan *)plan holdsOf:(id)object
{
	/* A union: where a variant of the object's entity does. */
	if ([plan.variants count] > 0) {
		for (ORMQueryPlan *variant in plan.variants) {
			NSEntityDescription *entity = [[[[object entity] managedObjectModel] entitiesByName] objectForKey:variant.entityName];
			if (entity != nil && [[object entity] isKindOfEntity:entity] && [self plan:variant holdsOf:object]) {
				return YES;
			}
		}
		return NO;
	}
	ORMPlanRun *run = [self runAskingOneObject:plan reason:NULL];
	return run != nil && (plan.condition == nil || [run holds:plan.condition object:object bindings:@{}]);
}

- (NSPredicate *)predicateForPlan:(ORMQueryPlan *)plan reason:(NSString **)reason
{
	/* A union: any variant's, each reading what it does (else asked of the
	 * object: -plan:holdsOf:). */
	if ([plan.variants count] > 0) {
		NSMutableArray *each = [NSMutableArray array];
		for (ORMQueryPlan *variant in plan.variants) {
			if (![variant.entityName isEqualToString:plan.entityName ?: @""]) {
				if (reason != NULL) {
					*reason = [NSString stringWithFormat:@"an alternative reads %@ only, which one predicate does not say",
					                                     variant.entityName];
				}
				return nil;
			}
			NSPredicate *predicate = [self predicateForPlan:variant reason:reason];
			if (predicate == nil) {
				return nil;
			}
			[each addObject:predicate];
		}
		return [NSCompoundPredicate orPredicateWithSubpredicates:each];
	}
	ORMPlanRun *run = [[ORMPlanRun alloc] init];
	run.interpreter = self;
	run.plan = plan;
	run.bindings = @{};
	run.equalities = @[];
	run.predicateOnly = YES;
	if (![run prepare] || [run.checks count] > 0) {
		if (reason != NULL) {
			*reason = run.error != nil ? [run.error localizedDescription]
			                           : [NSString stringWithFormat:@"it asks what one predicate cannot say: %@",
			                                                        [run.checkPart format] ?: @"?"];
		}
		return nil;
	}
	return run.storePredicate ?: [NSPredicate predicateWithValue:YES];
}

@end
