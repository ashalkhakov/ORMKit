/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import <CoreData/CoreData.h>
#import "ORMTuple.h"
#import "ORMCursor.h"
#import "ORMQueryInterpreter.h"
#import "ORMQueryPlan.h"

@implementation ORMBatch

+ (instancetype)batchWithObjects:(NSArray *)objects answers:(NSDictionary<NSString *, id> *)answers
{
	ORMBatch *batch = [[self alloc] init];
	batch->_objects = [objects copy] ?: @[];
	batch->_answers = [answers copy] ?: @{};
	return batch;
}

- (ORMBatch *)batchWithObjects:(NSArray *)objects
{
	return [ORMBatch batchWithObjects:objects answers:_answers];
}

- (ORMBatch *)batchAnswering:(NSString *)name with:(id)answer
{
	NSMutableDictionary *answers = [NSMutableDictionary dictionaryWithDictionary:_answers];
	[answers setObject:answer ?: [NSNull null] forKey:name];
	return [ORMBatch batchWithObjects:_objects answers:answers];
}

@end

#pragma mark Filter

@implementation ORMFilterCursor
{
	id<ORMCursor> _input;
	/* Weak: the evaluator (a plan's run) owns its cursor, and whoever reads
	 * the cursor holds the run. */
	__weak id<ORMBatchEvaluator> _evaluator;
}

- (instancetype)initWithInput:(id<ORMCursor>)input evaluator:(id<ORMBatchEvaluator>)evaluator
{
	if ((self = [super init])) {
		_input = input;
		_evaluator = evaluator;
	}
	return self;
}

- (BOOL)atEnd
{
	return _input.atEnd;
}

- (void)next:(NSUInteger)count completion:(void (^)(ORMBatch *batch, NSError *error))completion
{
	[_input next:count completion:^(ORMBatch *batch, NSError *error) {
		if (batch == nil) {
			completion(nil, error);
			return;
		}
		NSMutableArray *kept = [NSMutableArray array];
		self->_evaluator.answers = batch.answers;
		for (id object in batch.objects) {
			if ([self->_evaluator keeps:object]) {
				[kept addObject:object];
			}
		}
		self->_evaluator.answers = nil;
		completion([batch batchWithObjects:kept], nil);
	}];
}

@end

#pragma mark Bound joins

@implementation ORMBindJoinCursor
{
	id<ORMCursor> _input;
	NSString *_name;
	NSArray * (^_scope)(ORMBatch *);
	ORMBindRead _read;
	/* Without a scope, what was read once. */
	id _whole;
}

- (instancetype)initWithInput:(id<ORMCursor>)input
                         name:(NSString *)name
                        scope:(NSArray *(^)(ORMBatch *batch))scope
                         read:(ORMBindRead)read
{
	if ((self = [super init])) {
		_input = input;
		_name = [name copy];
		_scope = [scope copy];
		_read = [read copy];
	}
	return self;
}

- (BOOL)atEnd
{
	return _input.atEnd;
}

- (void)next:(NSUInteger)count completion:(void (^)(ORMBatch *batch, NSError *error))completion
{
	[_input next:count completion:^(ORMBatch *batch, NSError *error) {
		if (batch == nil) {
			completion(nil, error);
			return;
		}
		if ([batch.objects count] == 0) {
			completion(batch, nil);
			return;
		}
		if (self->_scope == nil && self->_whole != nil) {
			completion([batch batchAnswering:self->_name with:self->_whole], nil);
			return;
		}
		NSArray *values = self->_scope != nil ? self->_scope(batch) : nil;
		self->_read(values, ^(id answer, NSError *failed) {
			if (answer == nil) {
				completion(nil, failed);
				return;
			}
			if (self->_scope == nil) {
				self->_whole = answer;
			}
			completion([batch batchAnswering:self->_name with:answer], nil);
		});
	}];
}

@end

#pragma mark Pages

@implementation ORMPageReader
{
	id<ORMCursor> _input;
	id<ORMBatchEvaluator> _evaluator;
	NSArray<NSString *> *_titles;
	NSMutableSet<ORMTuple *> *_given;
	/* In order: the last object's rows. */
	NSMutableSet<ORMTuple *> *_previous;
	/* Sorting: each row read, @[ its object, the row ], until all are;
	 * then in order, and how many are given. */
	NSMutableArray<NSArray *> *_owned;
	BOOL _sorted;
	NSUInteger _taken;
}

- (instancetype)initWithInput:(id<ORMCursor>)input
                    evaluator:(id<ORMBatchEvaluator>)evaluator
                 columnTitles:(NSArray<NSString *> *)titles
{
	if ((self = [super init])) {
		_input = input;
		_evaluator = evaluator;
		_titles = [titles copy];
		_given = [NSMutableSet set];
	}
	return self;
}

- (BOOL)atEnd
{
	if ([_sortColumns count] > 0) {
		return _sorted && _taken >= [_owned count];
	}
	return _input.atEnd;
}

- (NSUInteger)rowsKept
{
	return [_given count] + [_previous count];
}

/* The batch's objects and rows, with its answers, added to the page. */
- (void)take:(ORMBatch *)batch objects:(NSMutableArray *)objects rows:(NSMutableArray *)rows
{
	_evaluator.answers = batch.answers;
	for (id object in batch.objects) {
		/* What making an object's rows makes, gone with it. */
		@autoreleasepool {
			BOOL own = _objectsApart || _rowsInOrder;
			NSMutableSet *given = own ? [NSMutableSet set] : _given;
			for (ORMTuple *tuple in [_evaluator rowsOf:object]) {
				if (![given containsObject:tuple] && !(_rowsInOrder && !_objectsApart && [_previous containsObject:tuple])) {
					/* The row given: its values, a plain array. */
					[rows addObject:[tuple values]];
					[_owned addObject:@[ object, tuple ]];
				}
				[given addObject:tuple];
			}
			if (_rowsInOrder && !_objectsApart && [given count] > 0) {
				_previous = given;
			}
		}
	}
	_evaluator.answers = nil;
	[objects addObjectsFromArray:batch.objects];
}

/* Batches until the page has its objects or the input is at its end: in
 * a loop while the input answers at once, from its completion when it
 * answers later. */
- (void)fill:(NSMutableArray *)objects
        rows:(NSMutableArray *)rows
        size:(NSUInteger)size
  completion:(void (^)(ORMQueryResult *page, NSError *error))completion
{
	while ([objects count] < size && !_input.atEnd) {
		NSObject *token = [[NSObject alloc] init];
		__block BOOL answered = NO, returned = NO;
		__block ORMBatch *next = nil;
		__block NSError *failed = nil;
		[_input next:size - [objects count] completion:^(ORMBatch *batch, NSError *error) {
			BOOL later = NO;
			@synchronized(token) {
				answered = YES;
				next = batch;
				failed = error;
				later = returned;
			}
			if (!later) {
				return;
			}
			if (batch == nil) {
				completion(nil, error);
				return;
			}
			[self take:batch objects:objects rows:rows];
			[self fill:objects rows:rows size:size completion:completion];
		}];
		BOOL now = NO;
		@synchronized(token) {
			returned = YES;
			now = answered;
		}
		if (!now) {
			/* Its completion goes on. */
			return;
		}
		if (next == nil) {
			completion(nil, failed);
			return;
		}
		[self take:next objects:objects rows:rows];
	}
	completion([ORMQueryResult resultWithObjects:objects columnTitles:_titles rows:rows], nil);
}

/* Two rows in the sort columns' order (@[ column index, ascending ] each):
 * a missing value first, values of one kind by their own order. */
static NSInteger
ORMCompareRows(NSArray *a, NSArray *b, void *context)
{
	for (NSArray *by in (__bridge NSArray *)context) {
		NSUInteger index = [[by firstObject] unsignedIntegerValue];
		id x = [a objectAtIndex:index];
		id y = [b objectAtIndex:index];
		BOOL xNone = x == [NSNull null], yNone = y == [NSNull null];
		NSComparisonResult order = NSOrderedSame;
		if (xNone || yNone) {
			order = xNone == yNone ? NSOrderedSame : xNone ? NSOrderedAscending : NSOrderedDescending;
		} else if ([x isKindOfClass:[NSNumber class]] && [y isKindOfClass:[NSNumber class]]) {
			order = [x compare:y];
		} else if ([x respondsToSelector:@selector(compare:)] && [x class] == [y class]) {
			order = [x compare:y];
		} else {
			order = [[x description] compare:[y description]];
		}
		if (order != NSOrderedSame) {
			return [[by lastObject] boolValue] ? order : -order;
		}
	}
	return NSOrderedSame;
}

/* The same, of rows @[ object, row ]. */
static NSInteger
ORMCompareOwnedRows(NSArray *a, NSArray *b, void *context)
{
	return ORMCompareRows([a lastObject], [b lastObject], context);
}

NSComparisonResult
ORMCompareRowsBy(NSArray *a, NSArray *b, NSArray<NSArray *> *sortColumns)
{
	return (NSComparisonResult)ORMCompareRows(a, b, (__bridge void *)sortColumns);
}

/* The next size of the sorted rows, with their objects. */
- (ORMQueryResult *)sortedPage:(NSUInteger)size
{
	NSUInteger end = MIN(_taken + size, [_owned count]);
	NSMutableArray *objects = [NSMutableArray array];
	NSMutableArray *rows = [NSMutableArray array];
	for (NSUInteger i = _taken; i < end; i++) {
		NSArray *owned = [_owned objectAtIndex:i];
		if ([objects indexOfObjectIdenticalTo:[owned firstObject]] == NSNotFound) {
			[objects addObject:[owned firstObject]];
		}
		[rows addObject:[(ORMTuple *)[owned lastObject] values]];
	}
	_taken = end;
	return [ORMQueryResult resultWithObjects:objects columnTitles:_titles rows:rows];
}

- (void)nextPage:(NSUInteger)size completion:(void (^)(ORMQueryResult *page, NSError *error))completion
{
	size = MAX(size, (NSUInteger)1);
	if ([_sortColumns count] == 0) {
		[self fill:[NSMutableArray array] rows:[NSMutableArray array] size:size completion:completion];
		return;
	}
	if (_sorted) {
		completion([self sortedPage:size], nil);
		return;
	}
	/* All of it first, then sorted. */
	_owned = [NSMutableArray array];
	[self readAll:size completion:completion];
}

/* The input read to its end, a batch at a time; then the rows sorted and
 * the first page given. */
- (void)readAll:(NSUInteger)size completion:(void (^)(ORMQueryResult *page, NSError *error))completion
{
	[self fill:[NSMutableArray array] rows:[NSMutableArray array] size:256
	completion:^(ORMQueryResult *page, NSError *error) {
		if (page == nil) {
			completion(nil, error);
			return;
		}
		if (!self->_input.atEnd) {
			[self readAll:size completion:completion];
			return;
		}
		[self->_owned sortUsingFunction:ORMCompareOwnedRows context:(__bridge void *)self->_sortColumns];
		self->_sorted = YES;
		completion([self sortedPage:size], nil);
	}];
}

@end

@implementation ORMSeek
{
	/* For each part of the order, whether its value can be nothing. */
	NSArray<NSNumber *> *_nullable;
}

+ (instancetype)seekWithSorts:(NSArray<NSArray *> *)sorts key:(NSArray<NSString *> *)key
{
	return [self seekWithSorts:sorts key:key entity:nil];
}

+ (instancetype)seekWithSorts:(NSArray<NSArray *> *)sorts key:(NSArray<NSString *> *)key entity:(NSEntityDescription *)entity
{
	if ([key count] == 0) {
		return nil;
	}
	NSMutableArray *order = [NSMutableArray arrayWithArray:sorts ?: @[]];
	NSMutableArray *nullable = [NSMutableArray array];
	for (NSArray *sort in sorts) {
		[nullable addObject:@(entity != nil && [self canBeNull:[sort firstObject] from:entity])];
	}
	for (NSString *part in key) {
		BOOL sorted = NO;
		for (NSArray *sort in sorts) {
			sorted = sorted || [[sort firstObject] isEqualToArray:@[ part ]];
		}
		if (!sorted) {
			[order addObject:@[ @[ part ], @YES ]];
			[nullable addObject:@NO];
		}
	}
	ORMSeek *seek = [[self alloc] init];
	seek->_order = [order copy];
	seek->_nullable = [nullable copy];
	return seek;
}

+ (BOOL)canBeNull:(NSArray<NSString *> *)keys from:(NSEntityDescription *)entity
{
	NSEntityDescription *at = entity;
	for (NSString *key in keys) {
		NSPropertyDescription *property = [[at propertiesByName] objectForKey:key];
		if (property == nil || [property isOptional]) {
			return YES;
		}
		if ([property isKindOfClass:[NSRelationshipDescription class]]) {
			NSRelationshipDescription *relationship = (NSRelationshipDescription *)property;
			if ([relationship isToMany]) {
				return YES;
			}
			at = [relationship destinationEntity];
		}
	}
	return NO;
}

- (NSArray<NSArray<NSArray *> *> *)after:(NSArray *)values
{
	if ([values count] != [_order count]) {
		return nil;
	}
	/* Nothing is less than any value, as Core Data's SQLite store and the
	 * OData spec have it (and FreeCoreData's stores): first ascending, last
	 * descending. (a > x) or (a = x and b > y) or ..., where for a part
	 * that can be nothing:
	 * - ascending after x: a > x; after nothing: a is something;
	 * - descending after x: a < x, or a is nothing; after nothing: none;
	 * - equal to nothing: a is nothing. */
	NSMutableArray *alternatives = [NSMutableArray array];
	for (NSUInteger i = 0; i < [_order count]; i++) {
		NSMutableArray *equal = [NSMutableArray array];
		for (NSUInteger j = 0; j < i; j++) {
			[equal addObject:@[ [[_order objectAtIndex:j] firstObject], @"=", [values objectAtIndex:j] ]];
		}
		NSArray *path = [[_order objectAtIndex:i] firstObject];
		id value = [values objectAtIndex:i];
		BOOL ascending = [[[_order objectAtIndex:i] lastObject] boolValue];
		BOOL nullable = i < [_nullable count] && [[_nullable objectAtIndex:i] boolValue];
		NSMutableArray *strict = [NSMutableArray array];
		if (value == [NSNull null]) {
			if (ascending) {
				[strict addObject:@[ path, @"!=", [NSNull null] ]];
			}
		} else {
			[strict addObject:@[ path, ascending ? @">" : @"<", value ]];
			if (!ascending && nullable) {
				[strict addObject:@[ path, @"=", [NSNull null] ]];
			}
		}
		for (NSArray *part in strict) {
			[alternatives addObject:[equal arrayByAddingObject:part]];
		}
	}
	return alternatives;
}

- (NSString *)orderText
{
	NSMutableArray *parts = [NSMutableArray array];
	for (NSArray *part in _order) {
		[parts addObject:[NSString stringWithFormat:@"%@%@", [[part firstObject] componentsJoinedByString:@"."],
		                                            [[part lastObject] boolValue] ? @"" : @" descending"]];
	}
	return [parts componentsJoinedByString:@", then "];
}

@end

ORMBatch *
ORMNextNow(id<ORMCursor> cursor, NSUInteger count, NSError **error)
{
	__block ORMBatch *next = nil;
	__block NSError *failed = nil;
	__block BOOL answered = NO;
	[cursor next:count completion:^(ORMBatch *batch, NSError *why) {
		next = batch;
		failed = why;
		answered = YES;
	}];
	if (!answered) {
		failed = [NSError errorWithDomain:ORMQueryPlanErrorDomain code:3
		                         userInfo:@{ NSLocalizedDescriptionKey: @"A cursor that should answer at once did not." }];
	}
	if (next == nil && error != NULL) {
		*error = failed;
	}
	return next;
}
