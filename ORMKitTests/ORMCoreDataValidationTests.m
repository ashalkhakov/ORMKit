/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMTestSupport.h"
#import <CoreData/CoreData.h>

/* What Core Data cannot enforce, as code (ORMCoreDataValidation.h). */
@interface ORMCoreDataValidationTests : ORMTestCase
@end

@implementation ORMCoreDataValidationTests

- (NSString *)diagramOf:(ORMEditor *)editor
{
	return [[editor.model.diagrams firstObject] identifier];
}

- (NSArray<NSString *> *)rolesOf:(NSString *)fact in:(ORMEditor *)editor
{
	return [[[editor.model elementWithId:fact] roles] valueForKey:@"identifier"];
}

- (NSString *)fact:(NSArray *)players reading:(NSString *)reading in:(ORMEditor *)editor
{
	NSString *fact = [editor.factTypeEditor addFactTypeWithPlayers:players reading:reading onDiagram:[self diagramOf:editor]
	                                             at:ORMAutomaticPlacement reason:NULL];
	XCTAssertNotNil(fact, @"%@", reading);
	return fact;
}

/* Staff: a person employed or retired, not both; known by a nickname or a
 * legal name; parents without cycles; dying no earlier than being born, and
 * only when born; of an age a child's or a pensioner's; and, as an
 * obligation, the employed with a legal name. */
- (ORMEditor *)staff
{
	ORMEditor *editor = [self newEditor];
	NSString *diagram = [self diagramOf:editor];
	NSString *person = [editor.objectTypeEditor addEntityTypeNamed:@"Person" referenceMode:@"id" kind:ORMReferenceModePopular
	                                    onDiagram:diagram at:ORMAutomaticPlacement reason:NULL];
	NSString *nickname = [editor.objectTypeEditor addValueTypeNamed:@"Nickname" dataType:@"VariableLengthTextDataType"
	                                     onDiagram:diagram at:ORMAutomaticPlacement reason:NULL];
	NSString *legalName = [editor.objectTypeEditor addValueTypeNamed:@"LegalName" dataType:@"VariableLengthTextDataType"
	                                      onDiagram:diagram at:ORMAutomaticPlacement reason:NULL];
	NSString *date = [editor.objectTypeEditor addValueTypeNamed:@"Date" dataType:@"DateAndTimeTemporalDataType" onDiagram:diagram
	                                        at:ORMAutomaticPlacement reason:NULL];
	NSString *age = [editor.objectTypeEditor addValueTypeNamed:@"Age" dataType:@"SignedIntegerNumericDataType" onDiagram:diagram
	                                       at:ORMAutomaticPlacement reason:NULL];

	NSString *employed = [[self rolesOf:[self fact:@[ person ] reading:@"{0} is employed" in:editor] in:editor]
		firstObject];
	NSString *retired = [[self rolesOf:[self fact:@[ person ] reading:@"{0} is retired" in:editor] in:editor]
		firstObject];
	XCTAssertNotNil(([editor.constraintEditor addSetComparisonConstraint:ORMExclusionConstraint sequences:@[ @[ employed ], @[ retired ] ]
	                                            reason:NULL]));

	NSArray *hasNickname = [self rolesOf:[self fact:@[ person, nickname ] reading:@"{0} has {1}" in:editor] in:editor];
	NSArray *hasLegalName = [self rolesOf:[self fact:@[ person, legalName ] reading:@"{0} has {1}" in:editor]
	                                   in:editor];
	[editor.constraintEditor setUnique:YES role:[hasNickname firstObject] reason:NULL];
	[editor.constraintEditor setUnique:YES role:[hasLegalName firstObject] reason:NULL];
	XCTAssertNotNil(([editor.constraintEditor addMandatoryConstraintOverRoles:@[ [hasNickname firstObject], [hasLegalName firstObject] ]
	                                                 reason:NULL]));

	NSArray *parent = [self rolesOf:[self fact:@[ person, person ] reading:@"{0} is parent of {1}" in:editor] in:editor];
	[editor.constraintEditor addUniquenessConstraintOverRoles:parent reason:NULL];
	XCTAssertNotNil(([editor.constraintEditor addRingConstraint:ORMRingAcyclic overRoles:parent reason:NULL]));

	NSArray *born = [self rolesOf:[self fact:@[ person, date ] reading:@"{0} was born on {1}" in:editor] in:editor];
	NSArray *died = [self rolesOf:[self fact:@[ person, date ] reading:@"{0} died on {1}" in:editor] in:editor];
	[editor.constraintEditor setUnique:YES role:[born firstObject] reason:NULL];
	[editor.constraintEditor setUnique:YES role:[died firstObject] reason:NULL];
	XCTAssertNotNil(([editor.constraintEditor addValueComparisonConstraint:@"GreaterThanOrEqual"
	                                           overRoles:@[ [died lastObject], [born lastObject] ]
	                                              reason:NULL]));
	XCTAssertNotNil(([editor.constraintEditor addSetComparisonConstraint:ORMSubsetConstraint
	                                         sequences:@[ @[ [died firstObject] ], @[ [born firstObject] ] ]
	                                            reason:NULL]));

	NSArray *hasAge = [self rolesOf:[self fact:@[ person, age ] reading:@"{0} has {1}" in:editor] in:editor];
	[editor.constraintEditor setUnique:YES role:[hasAge firstObject] reason:NULL];
	XCTAssertTrue(([editor.objectTypeEditor setValueConstraint:@"{0..17, 65..120}" of:age reason:NULL]));

	NSString *obligation = [editor.constraintEditor addSetComparisonConstraint:ORMSubsetConstraint
	                                                sequences:@[ @[ employed ], @[ [hasLegalName firstObject] ] ]
	                                                   reason:NULL];
	XCTAssertTrue(([editor.constraintEditor setModality:ORMDeontic of:obligation reason:NULL]));
	return editor;
}

- (ORMValidationGenerator *)generatorFor:(ORMEditor *)editor
{
	return [[ORMValidationGenerator alloc] initWithModel:editor.model mapping:nil name:@"Staff"];
}

/* A context over a store of the model the generator's mapping makes, in
 * memory. */
- (NSManagedObjectContext *)contextFor:(ORMEditor *)editor
{
	ORMCDModel *mapped = [[[ORMCoreDataMapper alloc] initWithModel:editor.model mapping:nil] map];
	NSPersistentStoreCoordinator *coordinator =
		[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:[mapped managedObjectModel]];
	NSError *error = nil;
	XCTAssertNotNil([coordinator addPersistentStoreWithType:NSInMemoryStoreType configuration:nil URL:nil options:nil
	                                                  error:&error],
	                @"%@", error);
	NSManagedObjectContext *context = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
	context.persistentStoreCoordinator = coordinator;
	return context;
}

/* The tables the generator writes, read back as the app reads them. */
- (ORMTables *)tablesOf:(ORMValidationGenerator *)generator
{
	NSData *data = [[[generator files] objectForKey:@"Staff.ormplans"] dataUsingEncoding:NSUTF8StringEncoding];
	id list = data != nil ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL] : nil;
	NSError *error = nil;
	ORMTables *tables = [ORMTables tablesWithPropertyList:list error:&error];
	XCTAssertNotNil(tables, @"%@", error);
	return tables;
}

/* The constraints the alethic violations of the object are of. */
- (NSArray<NSString *> *)broken:(NSManagedObject *)object by:(ORMValidator *)validator
{
	NSMutableArray *names = [NSMutableArray array];
	for (NSError *violation in [validator violationsOf:object deontic:NO]) {
		[names addObject:[violation.userInfo objectForKey:NSValidationKeyErrorKey] ?: @"?"];
	}
	return names;
}

/* Each kind of constraint Core Data cannot enforce is a rule of the
 * tables, which the driver checks: a person who meets them all, and one
 * who breaks each. */
- (void)testEachKindOfConstraintIsChecked
{
	ORMEditor *editor = [self staff];
	ORMValidationGenerator *generator = [self generatorFor:editor];
	XCTAssertEqual([generator.notes count], 0u, @"%@", generator.notes);
	XCTAssertEqual(generator.ruleCount, 7u);
	NSDictionary *files = [generator files];
	XCTAssertEqualObjects([[files allKeys] sortedArrayUsingSelector:@selector(compare:)],
	                      (@[ @"Staff.ormplans", @"StaffValidation.h", @"StaffValidation.m" ]));
	ORMTables *tables = [self tablesOf:generator];
	NSArray *kinds = [[[tables.rules objectForKey:@"Person"] valueForKeyPath:@"check.kind"]
		sortedArrayUsingSelector:@selector(compare:)];
	XCTAssertEqualObjects(kinds, (@[ @"any", @"any", @"any", @"compare", @"count", @"ring", @"within" ]));
	NSString *header = [files objectForKey:@"StaffValidation.h"];
	XCTAssertTrue([header containsString:@"#import \"Person+CoreDataClass.h\""], @"%@", header);
	XCTAssertTrue([header containsString:@"@interface Person (ORMValidation)"]);
	XCTAssertTrue([header containsString:@"- (BOOL)orm_validateConstraints:(NSError **)error;"]);
	XCTAssertTrue([[files objectForKey:@"StaffValidation.m"] containsString:@"[ORMValidator validatorNamed:@\"Staff\""]);

	ORMValidator *validator = [[ORMValidator alloc] initWithTables:tables];
	NSManagedObjectContext *context = [self contextFor:editor];
	NSManagedObject *ann = [NSEntityDescription insertNewObjectForEntityForName:@"Person" inManagedObjectContext:context];
	[ann setValuesForKeysWithDictionary:@{ @"nickname": @"Ann", @"age": @12, @"date": [NSDate dateWithTimeIntervalSince1970:0] }];
	NSError *error = nil;
	XCTAssertTrue([validator validate:ann error:&error], @"%@", error);
	/* Employed and retired: exclusion. */
	[ann setValuesForKeysWithDictionary:@{ @"isEmployed": @YES, @"isRetired": @YES }];
	XCTAssertEqualObjects([self broken:ann by:validator], @[ @"isEmployed" ]);
	[ann setValue:@NO forKey:@"isRetired"];
	/* Employed without a legal name: the obligation, told of, not enforced. */
	XCTAssertTrue([validator validate:ann error:NULL]);
	XCTAssertEqual([[validator violationsOf:ann deontic:YES] count], 1u);
	/* No name at all: inclusive-or. */
	[ann setValue:nil forKey:@"nickname"];
	XCTAssertEqualObjects([self broken:ann by:validator], @[ @"nickname" ]);
	[ann setValue:@"Ann" forKey:@"nickname"];
	/* Of an age neither a child's nor a pensioner's. */
	[ann setValue:@30 forKey:@"age"];
	XCTAssertEqualObjects([self broken:ann by:validator], @[ @"age" ]);
	[ann setValue:@70 forKey:@"age"];
	/* Dying before being born: value comparison. */
	[ann setValue:[NSDate dateWithTimeIntervalSince1970:-100] forKey:@"diedOnDate"];
	XCTAssertEqualObjects([self broken:ann by:validator], @[ @"diedOnDate" ]);
	/* Dying unborn: subset. */
	[ann setValue:nil forKey:@"date"];
	XCTAssertEqualObjects([self broken:ann by:validator], @[ @"diedOnDate" ]);
	[ann setValue:nil forKey:@"diedOnDate"];
	XCTAssertTrue([validator validate:ann error:NULL]);
	/* Her own grandparent: acyclic. */
	NSManagedObject *bob = [NSEntityDescription insertNewObjectForEntityForName:@"Person" inManagedObjectContext:context];
	[bob setValue:@"Bob" forKey:@"nickname"];
	[[ann mutableSetValueForKey:@"persons"] addObject:bob];
	XCTAssertTrue([validator validate:ann error:NULL]);
	[[bob mutableSetValueForKey:@"persons"] addObject:ann];
	XCTAssertEqualObjects([self broken:ann by:validator], @[ @"persons" ]);
}

/* A rule's note in the model is what its violation says, in the words of
 * the domain; the verbalization is kept under "ORMVerbalization". */
- (void)testAViolationSaysTheRulesNote
{
	ORMEditor *editor = [self staff];
	ORMConstraint *exclusion = nil;
	for (ORMConstraint *each in editor.model.constraints) {
		if (each.kind == ORMExclusionConstraint) {
			exclusion = each;
		}
	}
	XCTAssertNotNil(exclusion);
	XCTAssertTrue(([editor.elementEditor setNote:@"Someone employed\n  is not retired." of:exclusion.identifier reason:NULL]));
	ORMTables *tables = [self tablesOf:[self generatorFor:editor]];
	ORMValidator *validator = [[ORMValidator alloc] initWithTables:tables];
	NSManagedObjectContext *context = [self contextFor:editor];
	NSManagedObject *ann = [NSEntityDescription insertNewObjectForEntityForName:@"Person" inManagedObjectContext:context];
	[ann setValuesForKeysWithDictionary:@{ @"nickname": @"Ann", @"age": @12, @"date": [NSDate dateWithTimeIntervalSince1970:0],
	                                       @"isEmployed": @YES, @"isRetired": @YES }];
	NSArray<NSError *> *violations = [validator violationsOf:ann deontic:NO];
	XCTAssertEqual([violations count], 1u, @"%@", violations);
	NSError *violation = [violations firstObject];
	XCTAssertEqualObjects(violation.localizedDescription, @"Someone employed is not retired.");
	NSString *verbalized = [violation.userInfo objectForKey:@"ORMVerbalization"];
	XCTAssertTrue([verbalized length] > 0 && ![verbalized isEqualToString:violation.localizedDescription], @"%@", verbalized);
	/* A value range, which has no note in the model: said in plain words. */
	[ann setValuesForKeysWithDictionary:@{ @"isRetired": @NO, @"age": @30 }];
	violations = [validator violationsOf:ann deontic:NO];
	XCTAssertEqual([violations count], 1u, @"%@", violations);
	XCTAssertEqualObjects([violations firstObject].localizedDescription, @"A person's age is from 0 to 17 or from 65 to 120.");
	XCTAssertEqualObjects([[violations firstObject].userInfo objectForKey:@"ORMVerbalization"],
	                      @"The possible values of age are {0..17, 65..120}.");

	/* A ring over the roles of a noted uniqueness says nothing of the
	 * uniqueness's note. */
	ORMConstraint *ring = nil;
	for (ORMConstraint *each in editor.model.constraints) {
		ring = each.kind == ORMRingConstraint ? each : ring;
	}
	for (ORMConstraint *each in editor.model.constraints) {
		if (each.kind == ORMUniquenessConstraint && [[each allRoles] isEqualToArray:[ring allRoles]]) {
			XCTAssertTrue(([editor.elementEditor setNote:@"One is someone's parent once." of:each.identifier reason:NULL]));
		}
	}
	NSArray *rules = [[self tablesOf:[self generatorFor:editor]].rules objectForKey:@"Person"];
	NSMutableDictionary *notes = [NSMutableDictionary dictionary];
	for (ORMRule *rule in rules) {
		[notes setObject:rule.note ?: @"(none)" forKey:rule.constraint];
	}
	XCTAssertEqualObjects([notes objectForKey:ring.name ?: ring.identifier], @"(none)", @"%@", notes);

	/* A rule query's note, the same. */
	ORMEditor *reminders = [self reminders];
	ORMQuery *query = nil;
	for (ORMQuery *each in [ORMQuery queriesInModel:reminders.model]) {
		if ([each.name isEqualToString:@"OneOpenReminder"]) {
			query = each;
		}
	}
	XCTAssertTrue(([reminders.elementEditor setNote:@"A schedule has at most one open reminder." of:query.identifier reason:NULL]));
	ORMTables *ruled = [self tablesOf:[self generatorFor:reminders]];
	XCTAssertEqualObjects([[[ruled.rules objectForKey:@"Schedule"] firstObject] note], @"A schedule has at most one open reminder.");
	NSManagedObjectContext *saved = [self contextFor:reminders];
	NSManagedObject *schedule = [self scheduleIn:saved];
	NSManagedObject *another = [NSEntityDescription insertNewObjectForEntityForName:@"Reminder" inManagedObjectContext:saved];
	[another setValuesForKeysWithDictionary:@{ @"id": @3, @"schedule": schedule }];
	NSArray<NSError *> *open = [[[ORMValidator alloc] initWithTables:ruled] violationsOf:schedule deontic:NO];
	XCTAssertEqualObjects([open valueForKey:@"localizedDescription"], @[ @"A schedule has at most one open reminder." ]);
}

/* A subentity's objects meet their ancestors' rules and their own; the
 * category is on the topmost class with rules only. */
- (void)testSubentitiesMeetTheirParentsRules
{
	ORMEditor *editor = [self staff];
	NSString *diagram = [self diagramOf:editor];
	NSString *person = [[editor.model objectTypeNamed:@"Person"] identifier];
	NSString *employee = [editor.objectTypeEditor addEntityTypeNamed:@"Employee" referenceMode:nil kind:ORMReferenceModeNone
	                                      onDiagram:diagram at:ORMAutomaticPlacement reason:NULL];
	XCTAssertNotNil(([editor.objectTypeEditor addSubtype:employee of:person reason:NULL]));
	NSString *full = [[self rolesOf:[self fact:@[ employee ] reading:@"{0} is full time" in:editor] in:editor]
		firstObject];
	NSString *part = [[self rolesOf:[self fact:@[ employee ] reading:@"{0} is part time" in:editor] in:editor]
		firstObject];
	XCTAssertNotNil(([editor.constraintEditor addExclusiveOrConstraintOverRoles:@[ full, part ] reason:NULL]));

	ORMValidationGenerator *generator = [self generatorFor:editor];
	NSString *code = [[generator files] objectForKey:@"StaffValidation.m"];
	XCTAssertTrue([code containsString:@"@implementation Person (ORMValidation)"], @"%@", code);
	XCTAssertFalse([code containsString:@"@implementation Employee (ORMValidation)"], @"%@", code);
	ORMTables *tables = [self tablesOf:generator];
	ORMRuleCheck *exactlyOne = [[[tables.rules objectForKey:@"Employee"] firstObject] check];
	XCTAssertEqualObjects(exactlyOne.kind, @"count");
	XCTAssertTrue(exactlyOne.exactly);

	ORMValidator *validator = [[ORMValidator alloc] initWithTables:tables];
	NSManagedObjectContext *context = [self contextFor:editor];
	NSManagedObject *cy = [NSEntityDescription insertNewObjectForEntityForName:@"Employee" inManagedObjectContext:context];
	/* Neither named, nor full or part time: Person's rule, then Employee's. */
	XCTAssertEqualObjects([self broken:cy by:validator], (@[ @"nickname", @"isFullTime" ]));
	[cy setValuesForKeysWithDictionary:@{ @"nickname": @"Cy", @"isFullTime": @YES }];
	XCTAssertTrue([validator validate:cy error:NULL]);
	[cy setValue:@YES forKey:@"isPartTime"];
	XCTAssertEqualObjects([self broken:cy by:validator], @[ @"isFullTime" ]);
}

/* A Decimal's bound with a fraction is the validation's, not Core Data's:
 * Xcode's momc keeps only its whole part (issue #47). A whole bound stays
 * Core Data's. */
- (void)testAFractionalDecimalBoundIsChecked
{
	ORMEditor *editor = [self newEditor];
	NSString *diagram = [self diagramOf:editor];
	NSString *line = [editor.objectTypeEditor addEntityTypeNamed:@"OrderLine" referenceMode:@"id" kind:ORMReferenceModePopular
	                                  onDiagram:diagram at:ORMAutomaticPlacement reason:NULL];
	NSString *quantity = [editor.objectTypeEditor addValueTypeNamed:@"Quantity" dataType:@"DecimalNumericDataType"
	                                     onDiagram:diagram at:ORMAutomaticPlacement reason:NULL];
	NSString *price = [editor.objectTypeEditor addValueTypeNamed:@"Price" dataType:@"DecimalNumericDataType"
	                                  onDiagram:diagram at:ORMAutomaticPlacement reason:NULL];
	XCTAssertTrue(([editor.objectTypeEditor setValueConstraint:@"{0.001..}" of:quantity reason:NULL]));
	XCTAssertTrue(([editor.objectTypeEditor setValueConstraint:@"{1..}" of:price reason:NULL]));
	for (NSString *value in @[ quantity, price ]) {
		NSArray *roles = [self rolesOf:[self fact:@[ line, value ] reading:@"{0} asks for {1}" in:editor] in:editor];
		[editor.constraintEditor setUnique:YES role:[roles firstObject] reason:NULL];
	}

	ORMCoreDataMapper *mapper = [[ORMCoreDataMapper alloc] initWithModel:editor.model mapping:nil];
	ORMCDEntity *entity = [[mapper map] entityNamed:@"OrderLine"];
	XCTAssertNil([[entity attributeNamed:@"quantity"] minValue]);
	XCTAssertEqualObjects([[entity attributeNamed:@"price"] minValue], @"1");
	NSArray *unenforced = [[mapper.notes filteredArrayUsingPredicate:
		[NSPredicate predicateWithFormat:@"kind == %d", ORMMappingUnenforced]] valueForKey:@"elementId"];
	XCTAssertEqualObjects(unenforced, @[ quantity ]);

	ORMValidationGenerator *generator = [self generatorFor:editor];
	ORMTables *tables = [self tablesOf:generator];
	XCTAssertEqualObjects([[tables.rules objectForKey:@"OrderLine"] valueForKeyPath:@"check.kind"], @[ @"within" ]);
	ORMValidator *validator = [[ORMValidator alloc] initWithTables:tables];
	NSManagedObject *ordered = [NSEntityDescription insertNewObjectForEntityForName:@"OrderLine"
	                                                         inManagedObjectContext:[self contextFor:editor]];
	[ordered setValue:[NSDecimalNumber decimalNumberWithString:@"0.001"] forKey:@"quantity"];
	XCTAssertTrue([validator validate:ordered error:NULL]);
	[ordered setValue:[NSDecimalNumber zero] forKey:@"quantity"];
	XCTAssertEqualObjects([self broken:ordered by:validator], @[ @"quantity" ]);
}

/* Every example: code for what Core Data cannot enforce, and a note for
 * each constraint it cannot check. */
- (void)testFixturesGenerate
{
	NSMutableArray *files = [NSMutableArray arrayWithObject:@"StockMate.orm"];
	[files addObjectsFromArray:[self activeFactsFixtures]];
	NSUInteger rules = 0;
	for (NSString *file in files) {
		@autoreleasepool {
			ORMModel *model = [ORMModel modelOfDocument:[self fixtureDocument:file] reason:NULL];
			ORMValidationGenerator *generator = [[ORMValidationGenerator alloc] initWithModel:model mapping:nil
			                                                                             name:@"Model"];
			NSString *code = [[generator files] objectForKey:@"ModelValidation.m"];
			XCTAssertNotNil(code, @"%@", file);
			rules += generator.ruleCount;
		}
	}
	XCTAssertGreaterThan(rules, 100u);
}

- (void)testWritesOnlyWhatChanged
{
	ORMValidationGenerator *generator = [self generatorFor:[self staff]];
	NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
	NSError *error = nil;
	XCTAssertTrue([generator writeToDirectory:directory error:&error], @"%@", error);
	NSString *path = [directory stringByAppendingPathComponent:@"StaffValidation.m"];
	NSDate *written = [[[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL] fileModificationDate];
	XCTAssertNotNil(written);
	[[NSFileManager defaultManager] setAttributes:@{ NSFileModificationDate: [NSDate dateWithTimeIntervalSinceReferenceDate:0] } ofItemAtPath:path
	                                        error:NULL];
	XCTAssertTrue([generator writeToDirectory:directory error:&error], @"%@", error);
	XCTAssertEqualObjects([[[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL] fileModificationDate],
	                      [NSDate dateWithTimeIntervalSinceReferenceDate:0]);
	[[NSFileManager defaultManager] removeItemAtPath:directory error:NULL];
}

/* An absorbed value that may be left out (a trip's Distance: its
 * quantity and its unit, properties of the trip) is all of it or none:
 * set in part, it is refused. */
- (void)testAnAbsorbedValueIsWholeOrNone
{
	ORMEditor *editor = [self newEditor];
	NSString *text = @"Quantity is a value type.\n"
	                 @"Portable data type: Numeric: Decimal\n"
	                 @"DistanceUnit is an entity type.\n"
	                 @"Reference Mode: .code\n"
	                 @"Distance has Quantity\n"
	                 @"Each Distance has exactly one Quantity.\n"
	                 @"Distance is in DistanceUnit\n"
	                 @"Each Distance is in exactly one DistanceUnit.\n"
	                 @"For each Quantity and DistanceUnit, at most one Distance has that Quantity and is in that DistanceUnit.\n"
	                 @"This association with Quantity and DistanceUnit provides the preferred identification scheme for Distance.\n"
	                 @"Trip(.id) covered Distance (as Length)\n"
	                 @"Each Trip covered at most one Distance.\n"
	                 @"Trip started at Distance (as Start)\n"
	                 @"Each Trip started at exactly one Distance.\n";
	NSArray *failures = nil;
	XCTAssertTrue([[[ORMSentenceEditor alloc] initWithEditor:editor] addFromText:text failures:&failures], @"%@", failures);
	ORMValidationGenerator *generator = [self generatorFor:editor];
	ORMTables *tables = [self tablesOf:generator];
	/* The optional one has a rule; the mandatory one, whose parts Core
	 * Data requires, none. */
	NSArray *rules = [tables.rules objectForKey:@"Trip"];
	NSArray *names = [rules valueForKey:@"constraint"];
	XCTAssertTrue([names containsObject:@"LengthIsWhole"], @"%@", names);
	XCTAssertFalse([names containsObject:@"StartIsWhole"], @"%@", names);
	ORMRule *whole = [names containsObject:@"LengthIsWhole"] ? [rules objectAtIndex:[names indexOfObject:@"LengthIsWhole"]] : nil;
	XCTAssertEqualObjects([[whole keys] sortedArrayUsingSelector:@selector(compare:)],
	                      (@[ @"lengthDistanceUnit", @"lengthQuantity" ]));
	XCTAssertTrue([whole.text containsString:@"lengthQuantity and lengthDistanceUnit"], @"%@", whole.text);
	XCTAssertEqualObjects(whole.note, @"A trip's length has both a quantity and a distance unit, or neither.");

	ORMValidator *validator = [[ORMValidator alloc] initWithTables:tables];
	NSManagedObjectContext *context = [self contextFor:editor];
	NSManagedObject *km = [NSEntityDescription insertNewObjectForEntityForName:@"DistanceUnit" inManagedObjectContext:context];
	[km setValue:@"km" forKey:@"code"];
	NSManagedObject *trip = [NSEntityDescription insertNewObjectForEntityForName:@"Trip" inManagedObjectContext:context];
	[trip setValuesForKeysWithDictionary:@{ @"startQuantity": [NSDecimalNumber decimalNumberWithString:@"10"],
		                                    @"startDistanceUnit": km }];
	XCTAssertTrue([validator validate:trip error:NULL]);
	[trip setValue:[NSDecimalNumber decimalNumberWithString:@"12.5"] forKey:@"lengthQuantity"];
	XCTAssertEqualObjects([self broken:trip by:validator], @[ @"lengthQuantity" ]);
	[trip setValue:km forKey:@"lengthDistanceUnit"];
	XCTAssertTrue([validator validate:trip error:NULL]);
	[trip setValue:nil forKey:@"lengthQuantity"];
	XCTAssertEqual([[self broken:trip by:validator] count], 1u, @"%@", [self broken:trip by:validator]);
	[trip setValue:nil forKey:@"lengthDistanceUnit"];
	XCTAssertTrue([validator validate:trip error:NULL]);
}

/* A schedule and its reminders, and the rule that at most one of them is
 * open (not done), as LogBook has it. */
- (ORMEditor *)reminders
{
	ORMEditor *editor = [self newEditor];
	NSString *text = @"Moment is a value type.\n"
	                 @"Portable data type: Numeric: Signed Integer\n"
	                 @"Schedule is an entity type.\n"
	                 @"Reference Mode: .id\n"
	                 @"Reminder(.id) comes from Schedule\n"
	                 @"Each Reminder comes from at most one Schedule.\n"
	                 @"Reminder was done at Moment (as DoneAt)\n"
	                 @"Each Reminder was done at at most one Moment.\n"
	                 @"\n"
	                 @"Query OneOpenReminder:\n"
	                 @"It is impossible that:\n"
	                 @"Schedule (shown)\n"
	                 @"  + Reminder comes from that Schedule\n"
	                 @"    + count(Reminder) for Schedule > 1\n"
	                 @"    + not was done at Moment\n";
	NSArray *failures = nil;
	XCTAssertTrue([[[ORMSentenceEditor alloc] initWithEditor:editor] addFromText:text failures:&failures], @"%@", failures);
	return editor;
}

/* A schedule saved with an open reminder and a done one. */
- (NSManagedObject *)scheduleIn:(NSManagedObjectContext *)context
{
	NSManagedObject *schedule = [NSEntityDescription insertNewObjectForEntityForName:@"Schedule" inManagedObjectContext:context];
	[schedule setValue:@1 forKey:@"id"];
	NSManagedObject *open = [NSEntityDescription insertNewObjectForEntityForName:@"Reminder" inManagedObjectContext:context];
	[open setValuesForKeysWithDictionary:@{ @"id": @1, @"schedule": schedule }];
	NSManagedObject *done = [NSEntityDescription insertNewObjectForEntityForName:@"Reminder" inManagedObjectContext:context];
	[done setValuesForKeysWithDictionary:@{ @"id": @2, @"schedule": schedule, @"doneAt": @5 }];
	NSError *error = nil;
	XCTAssertTrue([context save:&error], @"%@", error);
	return schedule;
}

- (NSManagedObject *)reminder:(NSNumber *)number of:(NSManagedObject *)schedule
{
	for (NSManagedObject *reminder in [schedule valueForKey:@"reminders"]) {
		if ([[reminder valueForKey:@"id"] isEqual:number]) {
			return reminder;
		}
	}
	return nil;
}

/* The rules ORMKit makes itself, which have no constraint in the model:
 * each said in plain words, a subtype's in its subtype fact's note where
 * it has one. */
- (void)testAGeneratedRuleSaysItselfInPlainWords
{
	ORMEditor *editor = [self newEditor];
	NSString *text = @"Event is an entity type.\n"
	                 @"Reference Mode: .id\n"
	                 @"Portable data type: Other: Object ID\n"
	                 @"Quantity is a value type.\n"
	                 @"Portable data type: Numeric: Decimal(15, 3)\n"
	                 @"Event was at Quantity (as Mileage)\n"
	                 @"Each Event was at at most one Quantity.\n"
	                 @"MeteredEvent is an entity type.\n"
	                 @"Each MeteredEvent is by definition an Event that was at some Quantity.\n"
	                 @"FillUp is an entity type.\n"
	                 @"Each FillUp is a MeteredEvent.\n"
	                 @"OneOffFill is an entity type.\n"
	                 @"Each OneOffFill is a MeteredEvent.\n"
	                 @"UninsuredFill is an entity type.\n"
	                 @"Each UninsuredFill is a MeteredEvent.\n"
	                 @"\n"
	                 @"Query MeteredEventRule:\n"
	                 @"Derivation of MeteredEvent:\n"
	                 @"Event (shown)\n"
	                 @"  + was at Quantity\n";
	NSArray *failures = nil;
	XCTAssertTrue([[[ORMSentenceEditor alloc] initWithEditor:editor] addFromText:text failures:&failures], @"%@", failures);
	NSString *event = [[editor.model objectTypeNamed:@"Event"] identifier];
	NSString *country = [editor.objectTypeEditor addEntityTypeNamed:@"Country" referenceMode:@"code" kind:ORMReferenceModePopular
	                                                     onDiagram:nil at:NSZeroPoint reason:NULL];
	NSString *year = [editor.objectTypeEditor addValueTypeNamed:@"Year" dataType:@"SignedIntegerNumericDataType" onDiagram:nil
	                                                         at:NSZeroPoint reason:NULL];
	NSString *held = [editor.factTypeEditor addFactTypeWithPlayers:@[ event, country, year ] reading:@"{0} was held in {1} in {2}"
	                                                     onDiagram:nil at:NSZeroPoint reason:NULL];
	NSArray *roles = [self rolesOf:held in:editor];
	[editor.constraintEditor addUniquenessConstraintOverRoles:@[ roles[0], roles[1] ] reason:NULL];

	NSDictionary *rules = [self tablesOf:[self generatorFor:editor]].rules;
	NSMutableDictionary *notes = [NSMutableDictionary dictionary];
	for (NSString *entity in rules) {
		for (ORMRule *rule in [rules objectForKey:entity]) {
			if (rule.note != nil) {
				[notes setObject:rule.note forKey:[NSString stringWithFormat:@"%@.%@", entity, rule.constraint]];
			}
		}
	}
	XCTAssertEqualObjects([notes objectForKey:@"FillUp.FillUpIsAMeteredEvent"], @"A fill up is always a metered event.", @"%@", notes);
	XCTAssertEqualObjects([notes objectForKey:@"OneOffFill.OneOffFillIsAMeteredEvent"], @"A one off fill is always a metered event.",
	                      @"%@", notes);
	XCTAssertEqualObjects([notes objectForKey:@"UninsuredFill.UninsuredFillIsAMeteredEvent"],
	                      @"An uninsured fill is always a metered event.", @"%@", notes);
	XCTAssertEqualObjects([notes objectForKey:@"EventWasHeldInCountryInYear.country"],
	                      @"Where an event was held in a country in a year, the country is needed.", @"%@", notes);

	ORMFactType *subtyping = [[[editor.model objectTypeNamed:@"FillUp"] supertypeFacts] firstObject];
	XCTAssertTrue(([editor.elementEditor setNote:@"A fill-up has a mileage." of:subtyping.identifier reason:NULL]));
	rules = [self tablesOf:[self generatorFor:editor]].rules;
	ORMRule *isA = nil;
	for (ORMRule *rule in [rules objectForKey:@"FillUp"]) {
		isA = [rule.constraint isEqualToString:@"FillUpIsAMeteredEvent"] ? rule : isA;
	}
	XCTAssertEqualObjects(isA.note, @"A fill-up has a mileage.");

	/* "Exactly one": the mandatory says the uniqueness's note, said together. */
	NSString *place = [editor.objectTypeEditor addEntityTypeNamed:@"Place" referenceMode:@"name" kind:ORMReferenceModePopular
	                                                   onDiagram:nil at:NSZeroPoint reason:NULL];
	NSArray *at = [self rolesOf:[self fact:@[ event, place ] reading:@"{0} was at {1}" in:editor] in:editor];
	NSString *unique = [editor.constraintEditor addUniquenessConstraintOverRoles:@[ at[0] ] reason:NULL];
	XCTAssertNotNil(([editor.constraintEditor addMandatoryConstraintOverRoles:@[ at[0] ] reason:NULL]));
	XCTAssertTrue(([editor.elementEditor setNote:@"An event happens at one place." of:unique reason:NULL]));
	rules = [self tablesOf:[self generatorFor:editor]].rules;
	NSMutableArray *said = [NSMutableArray array];
	for (ORMRule *rule in [rules objectForKey:@"Event"]) {
		if ([rule.keys containsObject:@"place"]) {
			[said addObject:rule.note ?: @"(none)"];
		}
	}
	XCTAssertTrue([said count] > 0 && [[NSSet setWithArray:said] isEqualToSet:[NSSet setWithObject:@"An event happens at one place."]], @"%@", said);
}

/* A reminder deleted counts for nothing at the save: the open one deleted
 * and a new one opened in one change is one open, not two. The hook
 * processes the context's pending changes first, as a save does, which
 * takes the deleted one out of its schedule's reminders; and a rule asked
 * before (the validator, the interpreter) passes it by where its schedule
 * still holds it. */
- (void)testADeletedObjectCountsForNothing
{
	ORMEditor *editor = [self reminders];
	ORMTables *tables = [self tablesOf:[self generatorFor:editor]];
	XCTAssertEqualObjects([[tables.rules objectForKey:@"Schedule"] valueForKey:@"constraint"], @[ @"OneOpenReminder" ]);
	NSManagedObjectContext *context = [self contextFor:editor];
	ORMSaveHook *hook = [[ORMSaveHook alloc] initWithTables:tables];
	NSManagedObject *schedule = [self scheduleIn:context];
	NSManagedObject *open = [self reminder:@1 of:schedule];
	NSError *error = nil;

	/* Two open: refused. */
	NSManagedObject *another = [NSEntityDescription insertNewObjectForEntityForName:@"Reminder" inManagedObjectContext:context];
	[another setValuesForKeysWithDictionary:@{ @"id": @3, @"schedule": schedule }];
	XCTAssertFalse([hook prepareForSaveInContext:context error:&error]);
	XCTAssertTrue([[error localizedDescription] containsString:@"Reminder"], @"%@", error);
	[context rollback];

	/* Before the event's changes are processed, the schedule still holds
	 * the one deleted: the rule, asked of it, passes it by. */
	[context deleteObject:open];
	another = [NSEntityDescription insertNewObjectForEntityForName:@"Reminder" inManagedObjectContext:context];
	[another setValuesForKeysWithDictionary:@{ @"id": @3, @"schedule": schedule }];
	ORMValidator *validator = [[ORMValidator alloc] initWithTables:tables];
	XCTAssertEqualObjects([self broken:schedule by:validator], @[], @"%@", [schedule valueForKey:@"reminders"]);
	ORMRule *rule = [[tables.rules objectForKey:@"Schedule"] firstObject];
	ORMQueryInterpreter *interpreter = [[ORMQueryInterpreter alloc] initWithModel:[context.persistentStoreCoordinator managedObjectModel]];
	ORMQueryPlan *plan = [[rule.check.operands firstObject] plan];
	XCTAssertNotNil(plan);
	XCTAssertFalse([interpreter plan:plan holdsOf:schedule]);
	NSError *failed = nil;
	ORMQueryResult *rows = [interpreter executePlan:plan ofObjects:@[ schedule ] inContext:context error:&failed];
	XCTAssertNotNil(rows, @"%@", failed);
	XCTAssertEqual([rows.rows count], 0u);

	/* The hook, and the save. */
	XCTAssertTrue([hook prepareForSaveInContext:context error:&error], @"%@", error);
	XCTAssertTrue([context save:&error], @"%@", error);
	XCTAssertFalse([[schedule valueForKey:@"reminders"] containsObject:open]);
	XCTAssertEqual([[schedule valueForKey:@"reminders"] count], 2u);
}

/* The hook checks an object's own rules, not only those a change reaches
 * from another entity: a quote's currency is mandatory, but optional in
 * Core Data (Currency has a uniqueness constraint), and a quote saved
 * through the hook without one is refused, with no validateForInsert: of
 * the app's. */
- (void)testTheHookChecksAnObjectsOwnRules
{
	ORMEditor *editor = [self newEditor];
	NSString *text = @"Currency(.code) is an entity type.\n"
	                 @"Quote(.nr) asks Currency\n"
	                 @"Each Quote asks exactly one Currency.\n";
	NSArray *failures = nil;
	XCTAssertTrue([[[ORMSentenceEditor alloc] initWithEditor:editor] addFromText:text failures:&failures], @"%@", failures);
	ORMTables *tables = [self tablesOf:[self generatorFor:editor]];
	XCTAssertTrue([[tables.rules objectForKey:@"Quote"] count] > 0, @"%@", tables.rules);
	XCTAssertNil([tables.ruleBacks objectForKey:@"Quote"], @"its rules are its own");
	NSManagedObjectContext *context = [self contextFor:editor];
	NSEntityDescription *quoteEntity = [NSEntityDescription entityForName:@"Quote" inManagedObjectContext:context];
	NSString *key = nil;
	for (NSRelationshipDescription *relationship in [[quoteEntity relationshipsByName] allValues]) {
		key = [[[relationship destinationEntity] name] isEqualToString:@"Currency"] ? relationship.name : key;
	}
	XCTAssertTrue([[[quoteEntity relationshipsByName] objectForKey:key] isOptional], @"loosened for Core Data");
	ORMSaveHook *hook = [[ORMSaveHook alloc] initWithTables:tables];
	NSManagedObject *quote = [NSEntityDescription insertNewObjectForEntityForName:@"Quote" inManagedObjectContext:context];
	[quote setValue:@1 forKey:@"nr"];
	NSError *error = nil;
	XCTAssertFalse([hook prepareForSaveInContext:context error:&error], @"no currency");
	XCTAssertTrue([[error localizedDescription] rangeOfString:@"currency" options:NSCaseInsensitiveSearch].location != NSNotFound, @"%@", error);

	/* With one, it saves; taken away again, refused again. */
	NSManagedObject *currency = [NSEntityDescription insertNewObjectForEntityForName:@"Currency" inManagedObjectContext:context];
	[currency setValue:@"EUR" forKey:@"code"];
	[quote setValue:currency forKey:key];
	XCTAssertTrue([hook prepareForSaveInContext:context error:&error], @"%@", error);
	XCTAssertTrue([context save:&error], @"%@", error);
	[quote setValue:nil forKey:key];
	XCTAssertFalse([hook prepareForSaveInContext:context error:&error], @"updated without one");
}

/* A unary derived and stored is its object's flag, worked out at save:
 * true while the rule lists the object, false once it does not. A
 * schedule is open while one of its reminders is not done. */
- (void)testAUnaryIsWorkedOutAtSave
{
	ORMEditor *editor = [self newEditor];
	NSString *text = @"Moment is a value type.\n"
	                 @"Portable data type: Numeric: Signed Integer\n"
	                 @"Schedule is an entity type.\n"
	                 @"Reference Mode: .id\n"
	                 @"Reminder(.id) comes from Schedule\n"
	                 @"Each Reminder comes from at most one Schedule.\n"
	                 @"Reminder was done at Moment (as DoneAt)\n"
	                 @"Each Reminder was done at at most one Moment.\n"
	                 @"Schedule is open\n"
	                 @"** By query OpenSchedule.\n"
	                 @"\n"
	                 @"Query OpenSchedule:\n"
	                 @"Derivation of \"Schedule is open\":\n"
	                 @"Schedule (shown)\n"
	                 @"  + Reminder comes from that Schedule\n"
	                 @"    + not was done at Moment\n";
	NSArray *failures = nil;
	XCTAssertTrue([[[ORMSentenceEditor alloc] initWithEditor:editor] addFromText:text failures:&failures], @"%@", failures);
	ORMTables *tables = [self tablesOf:[self generatorFor:editor]];
	XCTAssertEqualObjects([tables.derivations valueForKey:@"kind"], @[ @"flag" ]);
	XCTAssertEqualObjects([tables.derivations valueForKey:@"target"], @[ @"isOpen" ]);
	NSManagedObjectContext *context = [self contextFor:editor];
	ORMSaveHook *hook = [[ORMSaveHook alloc] initWithTables:tables];
	NSManagedObject *schedule = [NSEntityDescription insertNewObjectForEntityForName:@"Schedule" inManagedObjectContext:context];
	[schedule setValue:@1 forKey:@"id"];
	NSManagedObject *reminder = [NSEntityDescription insertNewObjectForEntityForName:@"Reminder" inManagedObjectContext:context];
	[reminder setValuesForKeysWithDictionary:@{ @"id": @1, @"schedule": schedule }];
	NSError *error = nil;
	XCTAssertTrue([hook prepareForSaveInContext:context error:&error], @"%@", error);
	XCTAssertEqualObjects([schedule valueForKey:@"isOpen"], @YES, @"its reminder not done");
	XCTAssertTrue([context save:&error], @"%@", error);
	[reminder setValue:@5 forKey:@"doneAt"];
	XCTAssertTrue([hook prepareForSaveInContext:context error:&error], @"%@", error);
	XCTAssertEqualObjects([schedule valueForKey:@"isOpen"], @NO, @"done: open no more");
}

/* A uniqueness over a role that is optional holds where each role is
 * played: two orders of one shop for no one are fine. Core Data's
 * constraint would take the two missing people for the same one, so the
 * mapping gives none, and the rule alone checks it: two orders of the shop
 * for the same person refused. */
- (void)testAUniquenessOfAnOptionalRoleIsARuleAlone
{
	ORMEditor *editor = [self newEditor];
	NSString *text = @"Shop(.id) is an entity type.\n"
	                 @"Person(.id) is an entity type.\n"
	                 @"Order(.id) is of Shop\n"
	                 @"Each Order is of exactly one Shop.\n"
	                 @"Order is for Person\n"
	                 @"Each Order is for at most one Person.\n"
	                 @"For each Shop and Person, at most one Order is of that Shop and is for that Person.\n";
	NSArray *failures = nil;
	XCTAssertTrue([[[ORMSentenceEditor alloc] initWithEditor:editor] addFromText:text failures:&failures], @"%@", failures);
	ORMTables *tables = [self tablesOf:[self generatorFor:editor]];
	ORMRule *unique = nil;
	for (ORMRule *rule in [tables.rules objectForKey:@"Order"]) {
		unique = [rule.check.kind isEqualToString:@"unique"] ? rule : unique;
	}
	XCTAssertEqualObjects(unique.check.keys, (@[ @"shop", @"person" ]), @"checked as a rule");
	NSManagedObjectContext *context = [self contextFor:editor];
	NSEntityDescription *order = context.persistentStoreCoordinator.managedObjectModel.entitiesByName[@"Order"];
	for (NSArray *constraint in order.uniquenessConstraints) {
		XCTAssertFalse([constraint containsObject:@"person"], @"not Core Data's: %@", constraint);
	}
	ORMValidator *validator = [[ORMValidator alloc] initWithTables:tables];
	NSManagedObject *corner = [NSEntityDescription insertNewObjectForEntityForName:@"Shop" inManagedObjectContext:context];
	[corner setValue:@1 forKey:@"id"];
	NSManagedObject *ann = [NSEntityDescription insertNewObjectForEntityForName:@"Person" inManagedObjectContext:context];
	[ann setValue:@1 forKey:@"id"];
	for (NSNumber *n in @[ @1, @2 ]) {
		NSManagedObject *anyone = [NSEntityDescription insertNewObjectForEntityForName:@"Order" inManagedObjectContext:context];
		[anyone setValuesForKeysWithDictionary:@{ @"id": n, @"shop": corner }];
		XCTAssertEqualObjects([self broken:anyone by:validator], @[], @"an order for no one");
	}
	NSManagedObject *anns = [NSEntityDescription insertNewObjectForEntityForName:@"Order" inManagedObjectContext:context];
	[anns setValuesForKeysWithDictionary:@{ @"id": @3, @"shop": corner, @"person": ann }];
	NSError *error = nil;
	XCTAssertTrue([context save:&error], @"two orders for no one, one for Ann: %@", error);
	NSManagedObject *again = [NSEntityDescription insertNewObjectForEntityForName:@"Order" inManagedObjectContext:context];
	[again setValuesForKeysWithDictionary:@{ @"id": @4, @"shop": corner, @"person": ann }];
	XCTAssertFalse([validator validate:again error:&error], @"Ann's again");
}

/* A uniqueness the mapping gives an entity is a rule too: not every store
 * enforces Core Data's constraint (FreeCoreData's does not), and its words
 * are the model's. Two orders of one shop by one number: refused as validated,
 * as the constraint says; of another shop, or another number, kept. */
- (void)testAUniquenessIsChecked
{
	ORMEditor *editor = [self newEditor];
	NSString *text = @"Shop(.id) is an entity type.\n"
	                 @"Nr is a value type.\n"
	                 @"Portable data type: Numeric: Signed Integer\n"
	                 @"Order(.id) is of Shop\n"
	                 @"Each Order is of exactly one Shop.\n"
	                 @"Order has Nr\n"
	                 @"Each Order has exactly one Nr.\n"
	                 @"For each Shop and Nr, at most one Order is of that Shop and has that Nr.\n";
	NSArray *failures = nil;
	XCTAssertTrue([[[ORMSentenceEditor alloc] initWithEditor:editor] addFromText:text failures:&failures], @"%@", failures);
	ORMTables *tables = [self tablesOf:[self generatorFor:editor]];
	NSArray *rules = [tables.rules objectForKey:@"Order"];
	ORMRule *unique = nil;
	for (ORMRule *rule in rules) {
		unique = [rule.check.kind isEqualToString:@"unique"] ? rule : unique;
	}
	XCTAssertEqualObjects(unique.check.keys, (@[ @"shop", @"nr" ]));
	XCTAssertTrue([unique.text containsString:@"at most one Order is of that Shop and has that Nr"], @"%@", unique.text);
	for (ORMRule *rule in [tables.rules objectForKey:@"Shop"]) {
		XCTAssertFalse([rule.check.kind isEqualToString:@"unique"], @"an identifier is its store's key: %@", rule.text);
	}
	NSManagedObjectContext *context = [self contextFor:editor];
	ORMValidator *validator = [[ORMValidator alloc] initWithTables:tables];
	NSManagedObject *corner = [NSEntityDescription insertNewObjectForEntityForName:@"Shop" inManagedObjectContext:context];
	[corner setValue:@1 forKey:@"id"];
	NSManagedObject *market = [NSEntityDescription insertNewObjectForEntityForName:@"Shop" inManagedObjectContext:context];
	[market setValue:@2 forKey:@"id"];
	NSManagedObject *first = [NSEntityDescription insertNewObjectForEntityForName:@"Order" inManagedObjectContext:context];
	[first setValuesForKeysWithDictionary:@{ @"id": @1, @"shop": corner, @"nr": @7 }];
	NSManagedObject *elsewhere = [NSEntityDescription insertNewObjectForEntityForName:@"Order" inManagedObjectContext:context];
	[elsewhere setValuesForKeysWithDictionary:@{ @"id": @2, @"shop": market, @"nr": @7 }];
	XCTAssertEqualObjects([self broken:elsewhere by:validator], @[], @"another shop's 7");
	NSError *error = nil;
	XCTAssertTrue([context save:&error], @"%@", error);
	NSManagedObject *again = [NSEntityDescription insertNewObjectForEntityForName:@"Order" inManagedObjectContext:context];
	[again setValuesForKeysWithDictionary:@{ @"id": @3, @"shop": corner, @"nr": @7 }];
	XCTAssertFalse([validator validate:again error:&error], @"the corner shop's 7 again");
	XCTAssertTrue([[error description] containsString:@"at most one Order"], @"%@", error);
	[again setValue:@8 forKey:@"nr"];
	XCTAssertTrue([validator validate:again error:&error], @"%@", error);
}

@end
