/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMTestSupport.h"
#import <objc/runtime.h>

/* The projection, checked against what NORMA itself derived and saved in
 * its files: the underscored attributes are NORMA's own reading of the
 * model, so ORMKit's must agree with them. */
@interface ORMModelTests : ORMTestCase
@end

static NSString *
ORMMultiplicityText(ORMMultiplicity multiplicity)
{
	return @[ @"Unspecified", @"ZeroToOne", @"ZeroToMany", @"ExactlyOne", @"OneToMany", @"Indeterminate" ][multiplicity];
}

/* An object instance variable set as ARC would: weak where its property
 * is, else strong. */
static void
ORMSetObjectIvar(id object, Class owner, Ivar ivar, id value)
{
	BOOL weak = NO;
	unsigned int count = 0;
	objc_property_t *properties = class_copyPropertyList(owner, &count);
	for (unsigned int i = 0; i < count; i++) {
		const char *attributes = property_getAttributes(properties[i]);
		NSString *text = [NSString stringWithUTF8String:attributes];
		NSString *named = [NSString stringWithFormat:@",V%s", ivar_getName(ivar)];
		if ([text hasSuffix:named] || [text rangeOfString:[named stringByAppendingString:@","]].location != NSNotFound) {
			weak = [text rangeOfString:@",W"].location != NSNotFound;
		}
	}
	free(properties);
	void *slot = (char *)(__bridge void *)object + ivar_getOffset(ivar);
	if (weak) {
		*(__weak id *)slot = value;
	} else {
		*(__strong id *)slot = value;
	}
}

/* Every class of element ORMKit has. */
static NSArray<Class> *
ORMElementClasses(void)
{
	NSMutableArray<Class> *classes = [NSMutableArray array];
	int count = objc_getClassList(NULL, 0);
	Class *all = (Class *)calloc((size_t)count, sizeof(Class));
	count = objc_getClassList(all, count);
	for (int i = 0; i < count; i++) {
		for (Class c = all[i]; c != Nil; c = class_getSuperclass(c)) {
			if (c == [ORMElement class]) {
				[classes addObject:all[i]];
				break;
			}
		}
	}
	free(all);
	return classes;
}

/* A value of the ivar's class unlike any a new element holds: a
 * collection with something in it, a string, a new object. */
static id
ORMUnlikeValue(Ivar ivar)
{
	NSString *type = [NSString stringWithUTF8String:ivar_getTypeEncoding(ivar)];
	Class c = [NSObject class];
	if ([type length] > 3) {
		c = NSClassFromString([type substringWithRange:NSMakeRange(2, [type length] - 3)]) ?: c;
	}
	id marker = @"unlike";
	if ([c isSubclassOfClass:[NSString class]]) {
		return [[c alloc] initWithString:marker];
	}
	if ([c isSubclassOfClass:[NSArray class]] || [c isSubclassOfClass:[NSSet class]]
	    || [c isSubclassOfClass:[NSOrderedSet class]]) {
		return [[c alloc] initWithObjects:&marker count:1];
	}
	if ([c isSubclassOfClass:[NSDictionary class]]) {
		return [[c alloc] initWithObjects:&marker forKeys:&marker count:1];
	}
	if ([c isSubclassOfClass:[NSMapTable class]]) {
		NSMapTable *table = [NSMapTable strongToStrongObjectsMapTable];
		[table setObject:marker forKey:marker];
		return table;
	}
	if ([c isSubclassOfClass:[NSHashTable class]]) {
		NSHashTable *table = [NSHashTable hashTableWithOptions:NSPointerFunctionsStrongMemory];
		[table addObject:marker];
		return table;
	}
	if ([c isSubclassOfClass:[NSNumber class]]) {
		return @7;
	}
	if ([c isSubclassOfClass:[NSXMLElement class]]) {
		return [[NSXMLElement alloc] initWithName:marker];
	}
	return [[c alloc] init];
}

@implementation ORMModelTests

- (ORMModel *)model:(NSString *)name
{
	ORMModel *model = [ORMModel modelOfDocument:[self fixtureDocument:name] reason:NULL];
	XCTAssertNotNil(model);
	return model;
}

- (void)testItReadsEveryElementOfANormaModel
{
	ORMModel *model = [self model:@"StockMate.orm"];
	XCTAssertEqualObjects(model.name, @"StockMate");
	XCTAssertEqual([model.objectTypes count], (NSUInteger)53);
	XCTAssertEqual([model.factTypes count], (NSUInteger)66);
	XCTAssertEqual([model.constraints count], (NSUInteger)185);
	XCTAssertEqual([model.dataTypes count], (NSUInteger)7);
	XCTAssertEqual([model.notes count], (NSUInteger)1);
	XCTAssertEqual([model.diagrams count], (NSUInteger)4);
}

- (void)testAModelWithoutTheRootWrapperReads
{
	ORMModel *model = [self model:@"StockMate.CoRef.orm"];
	XCTAssertEqual([model.objectTypes count], (NSUInteger)53);
	XCTAssertEqual([model.diagrams count], (NSUInteger)0);
}

- (void)testMandatoryAndMultiplicityAgreeWithNorma
{
	for (NSString *name in [self normaFixtures]) {
		ORMModel *model = [self model:name];
		NSUInteger checked = 0;
		for (ORMFactType *fact in model.factTypes) {
			for (ORMRole *role in fact.roles) {
				NSString *mandatory = ORMAttribute(role.element, @"_IsMandatory");
				NSString *multiplicity = ORMAttribute(role.element, @"_Multiplicity");
				if (mandatory != nil) {
					XCTAssertEqual([mandatory isEqualToString:@"true"], role.isMandatory, @"%@: %@ role %lu", name,
					               fact.name, (unsigned long)role.index);
					checked++;
				}
				if (multiplicity != nil) {
					XCTAssertEqualObjects(ORMMultiplicityText([role multiplicity]), multiplicity, @"%@: %@ role %lu",
					                      name, fact.name, (unsigned long)role.index);
				}
			}
		}
		XCTAssertTrue(checked > 0, @"%@", name);
	}
}

- (void)testReferenceModesAndNamesAgreeWithNorma
{
	for (NSString *name in [self normaFixtures]) {
		ORMModel *each = [self model:name];
		for (ORMObjectType *type in each.objectTypes) {
			NSString *saved = ORMAttribute(type.element, @"_ReferenceMode");
			if (saved != nil) {
				XCTAssertEqualObjects(type.referenceMode ?: @"", saved, @"%@: %@", name, type.name);
			}
		}
		for (ORMFactType *fact in each.factTypes) {
			NSString *saved = ORMAttribute(fact.element, @"_Name");
			if (saved != nil) {
				XCTAssertEqualObjects([fact derivedName], saved, @"%@", name);
			}
		}
	}
	ORMModel *model = [self model:@"StockMate.orm"];
	/* Older NORMA named reference mode value types "Person Name". */
	XCTAssertEqualObjects([[[self model:@"ActiveFacts/Death.orm"] objectTypeNamed:@"Person"] displayName], @"Person(.Name)");
	XCTAssertEqualObjects([[model objectTypeNamed:@"Product"] displayName], @"Product(.Id)");
	XCTAssertEqualObjects([[model objectTypeNamed:@"Weight"] displayName], @"Weight(kg:)");
}

- (void)testAUnaryIsABinaryWithAnImplicitBoolean
{
	ORMModel *model = [self model:@"StockMate.orm"];
	ORMFactType *enabled = nil;
	for (ORMFactType *fact in model.factTypes) {
		if ([fact.name isEqualToString:@"WarehouseIsEnabled"]) {
			enabled = fact;
		}
	}
	XCTAssertNotNil(enabled);
	XCTAssertEqual([enabled.roles count], (NSUInteger)2);
	XCTAssertEqual([enabled arity], (NSUInteger)1);
	XCTAssertTrue([enabled isUnary]);
	XCTAssertTrue([[enabled.roles lastObject] player].isImplicitBooleanValue);
	XCTAssertFalse([[model visibleObjectTypes] containsObject:[[enabled.roles lastObject] player]]);
}

- (void)testConstraintsAreReadWithTheirArguments
{
	ORMModel *model = [self model:@"StockMate.orm"];
	ORMConstraint *ring = nil;
	ORMConstraint *equality = nil;
	for (ORMConstraint *constraint in model.constraints) {
		if (constraint.kind == ORMRingConstraint) {
			ring = constraint;
		} else if (constraint.kind == ORMEqualityConstraint) {
			equality = constraint;
		}
	}
	XCTAssertEqual(ring.ringType, ORMRingAcyclic);
	XCTAssertEqual([[ring allRoles] count], (NSUInteger)2);
	XCTAssertEqual([equality.roleSequences count], (NSUInteger)2);
	ORMObjectType *street = [model objectTypeNamed:@"Street"];
	XCTAssertFalse(street.preferredIdentifier.isInternal);
	XCTAssertEqual([[street.preferredIdentifier allRoles] count], (NSUInteger)3);
	XCTAssertEqual(street.preferredIdentifier.preferredIdentifierFor, street);
}

- (void)testReadingsKeepTheirHyphenBinding
{
	ORMModel *model = [self model:@"StockMate.orm"];
	NSMutableArray *texts = [NSMutableArray array];
	for (ORMFactType *fact in model.factTypes) {
		[texts addObject:[[fact primaryReading] text] ?: @""];
	}
	XCTAssertTrue([texts containsObject:@"{0} includes first- {1}"]);
}

- (void)testDiagramsShowTheirSubjects
{
	ORMModel *model = [self model:@"StockMate.orm"];
	for (ORMDiagram *diagram in model.diagrams) {
		XCTAssertTrue([[diagram allShapes] count] > 0);
		for (ORMShape *shape in [diagram allShapes]) {
			XCTAssertNotNil(shape.subject, @"%@ in %@", shape.identifier, diagram.name);
			XCTAssertTrue(NSWidth(shape.bounds) > 0);
			if (shape.kind == ORMShapeFactType) {
				XCTAssertEqual([shape.roleDisplayOrder count], [shape.factType.roles count]);
			}
		}
	}
	ORMDiagram *products = [model.diagrams firstObject];
	XCTAssertEqualObjects(products.name, @"Products");
	XCTAssertNotNil([products shapeForSubject:[[model objectTypeNamed:@"Product"] identifier]]);
}

- (void)testValueConstraintsShowAsADiagramDoes
{
	NSString *reason = nil;
	ORMEditor *editor = [self newEditor];
	NSString *gender = [editor.objectTypeEditor addValueTypeNamed:@"Gender" dataType:@"FixedLengthTextDataType" onDiagram:nil
	                                          at:NSZeroPoint reason:&reason];
	XCTAssertTrue([editor.objectTypeEditor setValueConstraint:@"{'M', 'F'}" of:gender reason:&reason], @"%@", reason);
	XCTAssertEqualObjects([[[editor.model elementWithId:gender] valueConstraint] displayText], @"{'M', 'F'}");
	XCTAssertTrue([editor.objectTypeEditor setValueConstraint:@"(0..100]" of:gender reason:&reason], @"%@", reason);
	XCTAssertEqualObjects([[[editor.model elementWithId:gender] valueConstraint] displayText], @"{(0..100]}");
}


- (void)testASnapshotHoldsEveryValueAndLinkOfAnElementButItsXML
{
	NSArray<Class> *classes = ORMElementClasses();
	XCTAssertGreaterThan([classes count], (NSUInteger)20);
	NSMutableArray *kept = [NSMutableArray array];
	for (Class cls in classes) {
		ORMElement *blank = [[cls alloc] init];
		XCTAssertTrue([[blank snapshot] hasStateOf:blank], @"%@", cls);
		for (Class c = cls; c != [NSObject class]; c = class_getSuperclass(c)) {
			unsigned int count = 0;
			Ivar *ivars = class_copyIvarList(c, &count);
			for (unsigned int i = 0; i < count; i++) {
				/* Where it is written is the writer's, not the model's. */
				if (c == [ORMElement class] && strcmp(ivar_getName(ivars[i]), "_element") == 0) {
					continue;
				}
				NSString *name = [NSString stringWithFormat:@"%@ %s", cls, ivar_getName(ivars[i])];
				ORMElement *changed = [blank snapshot];
				const char *type = ivar_getTypeEncoding(ivars[i]);
				if (type[0] == '@') {
					id value = ORMUnlikeValue(ivars[i]);
					[kept addObject:value];
					ORMSetObjectIvar(changed, c, ivars[i], value);
				} else {
					unsigned char *bytes = (unsigned char *)(__bridge void *)changed + ivar_getOffset(ivars[i]);
					bytes[0] ^= 1;
				}
				XCTAssertFalse([changed hasStateOf:blank], @"-hasStateOf: misses %@", name);
				ORMElement *snapshot = [changed snapshot];
				XCTAssertTrue([snapshot hasStateOf:changed], @"-takeStateOf: misses %@", name);
				[blank restoreSnapshot:changed];
				XCTAssertTrue([blank hasStateOf:changed], @"-restoreSnapshot: misses %@", name);
				[blank restoreSnapshot:[[cls alloc] init]];
			}
			free(ivars);
		}
	}
}

- (void)testASnapshotRestoresAModelElementAsItWas
{
	ORMModel *model = [self model:@"StockMate.orm"];
	for (ORMElement *element in [(NSArray<ORMElement *> *)model.objectTypes arrayByAddingObjectsFromArray:model.factTypes]) {
		ORMElement *before = [element snapshot];
		XCTAssertTrue([before hasStateOf:element], @"%@", element.name);
		XCTAssertTrue(before != element);
	}
	ORMObjectType *type = [model.objectTypes firstObject];
	ORMElement *before = [type snapshot];
	NSUInteger roles = [type.playedRoles count];
	XCTAssertGreaterThan(roles, (NSUInteger)0);
	[type setValue:@[] forKey:@"playedRoles"];
	XCTAssertFalse([type hasStateOf:before]);
	[type restoreSnapshot:before];
	XCTAssertEqual([type.playedRoles count], roles);
	XCTAssertTrue([type hasStateOf:before]);
}

@end
