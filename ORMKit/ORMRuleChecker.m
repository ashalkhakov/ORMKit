/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMRuleChecker.h"
#import "ORMQueryPlanner.h"
#if __has_include(<ORMRuntime/ORMRuntime.h>)
#import <ORMRuntime/ORMRuntime.h>
#else
#import "ORMRuntime.h"
#endif
#import "ORMCDModel+CoreData.h"
#import <CoreData/CoreData.h>

@interface ORMQueryPlan (ORMRuleChecker)
/* A value calculation's plan, its computed column counting its values
 * (distinct) and then giving the one where there is one (value); nil where
 * its last column computes no aggregate of a bag. */
- (ORMQueryPlan *)countingPlan;
@end

@interface ORMRuleViolation ()
@property (nonatomic, readwrite, strong) ORMQuery *rule;
@property (nonatomic, readwrite, copy) NSArray *values;
@property (nonatomic, readwrite, copy) NSString *text;
@end

@implementation ORMRuleViolation

- (NSString *)description
{
	return self.text;
}

@end

/* A value of a row as it is said: an identifier, a value, or the object. */
static NSString *
ORMRowValueText(id value)
{
	if (value == nil || value == [NSNull null]) {
		return @"none";
	}
	if ([value isKindOfClass:[NSManagedObject class]]) {
		return [NSString stringWithFormat:@"a %@", [[(NSManagedObject *)value entity] name]];
	}
	if ([value isKindOfClass:[NSArray class]]) {
		/* An object identified by several values: "(4, 1, Reserve 1)". */
		NSMutableArray *parts = [NSMutableArray array];
		for (id part in value) {
			[parts addObject:ORMRowValueText(part)];
		}
		return [NSString stringWithFormat:@"(%@)", [parts componentsJoinedByString:@", "]];
	}
	return [value description];
}


@implementation ORMRuleChecker
{
	ORMQueryPlanner *_planner;
	NSMutableArray<NSString *> *_unchecked;
}

- (instancetype)initWithModel:(ORMModel *)model mapping:(ORMCoreDataMapping *)mapping
{
	if ((self = [super init])) {
		_model = model;
		_planner = [[ORMQueryPlanner alloc] initWithModel:model mapping:mapping];
		_coreData = _planner.coreData;
		NSMutableArray *rules = [NSMutableArray array];
		NSMutableArray *values = [NSMutableArray array];
		for (ORMQuery *query in [ORMQuery queriesInModel:model]) {
			if (query.kind == ORMQueryConstraint) {
				[rules addObject:query];
			} else if (query.kind == ORMQueryCalculation && query.calculationFunction == ORMCalculationValue) {
				[values addObject:query];
			}
		}
		_rules = rules;
		_valueCalculations = values;
		_unchecked = [NSMutableArray array];
	}
	return self;
}

- (NSArray<NSString *> *)unchecked
{
	return [_unchecked copy];
}

- (NSArray<ORMRuleViolation *> *)violationsInContext:(NSManagedObjectContext *)context
                                               limit:(NSUInteger)limit
                                               error:(NSError **)error
{
	[_unchecked removeAllObjects];
	NSMutableArray *violations = [NSMutableArray array];
	ORMQueryInterpreter *interpreter =
		[[ORMQueryInterpreter alloc] initWithModel:context.persistentStoreCoordinator.managedObjectModel];
	for (ORMQuery *rule in _rules) {
		ORMQueryPlan *plan = [_planner planForQuery:rule];
		if ([plan.notes count] > 0) {
			[_unchecked addObject:[NSString stringWithFormat:@"%@: %@", rule.name,
			                                                 [plan.notes componentsJoinedByString:@" "]]];
			continue;
		}
		__block ORMQueryResult *page = nil;
		__block NSError *failed = nil;
		__block NSString *refused = nil;
		[context performBlockAndWait:^{
			/* A rule the store cannot say is one rule unchecked, not the
			 * check given up. */
			@try {
				ORMQueryCursor *cursor = [interpreter cursorForPlan:plan inContext:context error:&failed];
				page = cursor != nil ? [cursor nextPage:MAX(limit, (NSUInteger)1) error:&failed] : nil;
			} @catch (NSException *exception) {
				refused = [exception reason] ?: [exception name];
			}
		}];
		if (refused != nil) {
			[_unchecked addObject:[NSString stringWithFormat:@"%@: the store cannot run it: %@", rule.name, refused]];
			continue;
		}
		if (page == nil) {
			if (error != NULL) {
				*error = failed;
			}
			return nil;
		}
		/* A row for each: what the rule lists of it; a rule that lists
		 * nothing, its object read. */
		NSArray *rows = [page.columnTitles count] > 0 ? page.rows : nil;
		NSUInteger count = rows != nil ? [rows count] : [page.objects count];
		for (NSUInteger i = 0; i < count && i < limit; i++) {
			ORMRuleViolation *violation = [[ORMRuleViolation alloc] init];
			violation.rule = rule;
			NSMutableArray *parts = [NSMutableArray array];
			if (rows != nil) {
				NSArray *row = [rows objectAtIndex:i];
				violation.values = row;
				for (NSUInteger c = 0; c < [row count] && c < [page.columnTitles count]; c++) {
					[parts addObject:[NSString stringWithFormat:@"%@ %@", [page.columnTitles objectAtIndex:c],
					                                            ORMRowValueText([row objectAtIndex:c])]];
				}
			} else {
				violation.values = @[];
				[parts addObject:ORMRowValueText([page.objects objectAtIndex:i])];
			}
			violation.text = [NSString stringWithFormat:@"%@: %@.", rule.name, [parts componentsJoinedByString:@", "]];
			[violations addObject:violation];
		}
	}
	for (ORMQuery *calculation in _valueCalculations) {
		NSArray *found = [self moreThanOneValueOf:calculation inContext:context interpreter:interpreter limit:limit
		                                    error:error];
		if (found == nil) {
			return nil;
		}
		[violations addObjectsFromArray:found];
	}
	return violations;
}

/* The objects a value calculation finds more than one value for: its plan,
 * its column counting the values instead. A union's (docs/QUERIES.md,
 * Alternatives that list one node): each variant's, an object's values
 * theirs together. */
- (NSArray<ORMRuleViolation *> *)moreThanOneValueOf:(ORMQuery *)calculation
                                          inContext:(NSManagedObjectContext *)context
                                        interpreter:(ORMQueryInterpreter *)interpreter
                                              limit:(NSUInteger)limit
                                              error:(NSError **)error
{
	ORMQueryPlan *plan = [_planner planForQuery:calculation];
	ORMPlanColumn *computed = [plan.columns lastObject];
	if ([plan.notes count] > 0 || computed.value == nil) {
		[_unchecked addObject:[NSString stringWithFormat:@"%@: %@", calculation.name,
		                                                 [plan.notes componentsJoinedByString:@" "] ?: @"?"]];
		return @[];
	}
	/* For each object, by its row's other columns: how many values each
	 * variant finds, and the one where it finds one. */
	NSMutableArray *keys = [NSMutableArray array];
	NSMutableDictionary<NSArray *, NSMutableArray<NSNumber *> *> *counts = [NSMutableDictionary dictionary];
	NSMutableDictionary<NSArray *, NSMutableSet *> *ones = [NSMutableDictionary dictionary];
	NSArray *titles = nil;
	for (ORMQueryPlan *each in [plan.variants count] > 0 ? plan.variants : @[ plan ]) {
		ORMQueryPlan *counting = [each countingPlan];
		if (counting == nil) {
			[_unchecked addObject:[NSString stringWithFormat:@"%@: its value is no aggregate of a bag.", calculation.name]];
			return @[];
		}
		__block ORMQueryResult *result = nil;
		__block NSError *failed = nil;
		[context performBlockAndWait:^{
			result = [interpreter executePlan:counting inContext:context error:&failed];
		}];
		if (result == nil) {
			if (error != NULL) {
				*error = failed;
			}
			return nil;
		}
		titles = titles ?: result.columnTitles;
		for (NSArray *row in result.rows) {
			NSArray *key = [row subarrayWithRange:NSMakeRange(0, [row count] - 2)];
			NSNumber *found = [row objectAtIndex:[row count] - 2];
			id one = [row lastObject];
			if (![found isKindOfClass:[NSNumber class]]) {
				continue;
			}
			if ([counts objectForKey:key] == nil) {
				[keys addObject:key];
				[counts setObject:[NSMutableArray array] forKey:key];
				[ones setObject:[NSMutableSet set] forKey:key];
			}
			[[counts objectForKey:key] addObject:found];
			if ([found unsignedIntegerValue] == 1 && one != [NSNull null]) {
				[[ones objectForKey:key] addObject:one];
			}
		}
	}
	NSMutableArray *found = [NSMutableArray array];
	for (NSArray *key in keys) {
		if ([found count] >= limit) {
			break;
		}
		/* Exact where each variant finds one value at most (those values
		 * apart), or one variant alone finds any; else at least the most
		 * any finds, which may share values with another's. */
		NSArray *each = [counts objectForKey:key];
		NSUInteger most = [[each valueForKeyPath:@"@max.unsignedIntegerValue"] unsignedIntegerValue];
		NSUInteger singles = [[ones objectForKey:key] count];
		NSUInteger finding = 0;
		for (NSNumber *count in each) {
			finding += [count unsignedIntegerValue] > 0 ? 1 : 0;
		}
		BOOL exact = most <= 1 || finding <= 1;
		NSUInteger values = most <= 1 ? singles : MAX(most, singles);
		if (values < 2) {
			continue;
		}
		ORMRuleViolation *violation = [[ORMRuleViolation alloc] init];
		violation.rule = calculation;
		violation.values = [key arrayByAddingObject:@(values)];
		violation.text = [NSString stringWithFormat:@"%@: %@ %@ has %@%lu values.", calculation.name, [titles firstObject],
		                                            ORMRowValueText([key firstObject]), exact ? @"" : @"at least ",
		                                            (unsigned long)values];
		[found addObject:violation];
	}
	return found;
}

@end

@implementation ORMQueryPlan (ORMRuleChecker)

/* A value calculation's plan, its computed column counting its values
 * (distinct) and then giving the one where there is one (value); nil where
 * its last column computes no aggregate of a bag. */
- (ORMQueryPlan *)countingPlan
{
	ORMPlanColumn *computed = [self.columns lastObject];
	ORMPlanValue *value = computed.value;
	if (value.bag == nil) {
		return nil;
	}
	NSMutableArray *columns = [NSMutableArray arrayWithArray:self.columns];
	[columns removeLastObject];
	for (NSString *function in @[ @"distinct", @"value" ]) {
		ORMPlanValue *each = [ORMPlanValue aggregate:function of:value.column in:value.bag where:value.groupColumn
		                                          is:value.groupPath];
		[columns addObject:[ORMPlanColumn columnTitled:computed.title node:computed.nodeId value:each]];
	}
	return [ORMQueryPlan planReading:self.entityName where:self.condition columns:columns sorts:@[] notes:@[]
	                     definitions:self.definitions];
}

@end
