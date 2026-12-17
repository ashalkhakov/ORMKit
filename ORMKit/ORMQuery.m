/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMQuery.h"
#import "ORMEditorPriv.h"
#import "ORMXML.h"
#import "ORMModelPriv.h"
#import "ORMQueryExpression.h"

@interface ORMQueryExpression (ORMQuery)
/* An expression as a term: a node's variable, a constant, a function. */
- (ORMTerm *)termWith:(NSDictionary *)variables;

/* What kind of value the expression gives: N a number, T a moment or a
 * date, ? another (text, a truth value, an object), by the kinds of the
 * nodes given (by id). A quoted constant is text, or a date where one is
 * wanted. */
- (unichar)kindWithNumeric:(NSSet *)numeric temporal:(NSSet *)temporal;

/* What a function does not take, in the expression: an argument of
 * another kind than it wants, and the kind (N or T) in *wanted; nil where
 * each is of the kind wanted. */
- (ORMQueryExpression *)wrongKindWithNumeric:(NSSet *)numeric temporal:(NSSet *)temporal wanted:(unichar *)wanted;

/* Why an aggregate cannot be the value node's, under the node: each node
 * it is for that node or above it, what it aggregates below them, a total
 * or an average of numbers, a count of a type given; nil where it can. */
- (NSString *)refusalAsAggregateUnder:(ORMQueryNode *)under byId:(NSDictionary *)byId numeric:(NSSet *)numeric given:(ORMObjectType *)given;
@end

@interface ORMStoredQuery (ORMQuery)
/* A variant of a calculation whose node was in an alternative it leaves
 * out: its node of the same object type and label, which is the same
 * object (the query's in another alternative). */
- (void)keepCalculatedOf:(ORMStoredQuery *)query;

/* A query whose alternatives list the same node (Asset1 in each of "owned
 * by the User, or in a place a crew of the User's covers"): one query for
 * each alternative, the others left out, each split again where it has
 * such alternatives too; its rows are theirs, together (docs/QUERIES.md,
 * Alternatives that list one node). The query alone where it has none. */
- (NSArray<ORMStoredQuery *> *)unionVariantsBlocked:(NSString **)blocked outer:(NSString **)outer;

/* A rule whose alternatives list the same node, each listing one node for
 * each role ("a vehicle's owner drives it, or a crew's member drives what
 * lies in the places the crew covers"): a rule for each (-unionVariantsBlocked:outer:).
 * nil for a rule that is not so, or one whose variant does not list one of
 * each role. */
- (NSArray<ORMStoredQuery *> *)alternativeRulesFor:(ORMFactType *)fact;

/* The query with its steps through derived fact types put as their rules'
 * paths: one query, or one for each alternative of a rule a step goes
 * through as -splitsThrough: says (and one more for the facts entered of a
 * fact type partly derived), their rows the query's together. The steps of
 * kept are gone through as they are. nil, and why in the notes, where it
 * cannot be. */
- (NSArray<ORMStoredQuery *> *)expansionsIn:(ORMModel *)model notes:(NSMutableArray<NSString *> *)notes depth:(NSUInteger)depth kept:(NSSet<NSString *> *)kept;
@end

@interface ORMQueryNode (ORMQuery)
/* Whether the node can be a part's column: of the part's player, or its
 * value type. */
- (BOOL)isOfPart:(ORMRole *)part;

/* A step's node as the outline names it, above its steps: its type's
 * name, and which of the step's nodes of that type it is where there are
 * several ("Employee (2)"). */
- (NSString *)outlineNameUnder:(ORMQueryStep *)step;
@end

@interface ORMFactType (ORMQuery)
/* NORMA's rule for the fact type, as a derivation query: the path's root
 * its root node; each role it joins by a step from the node the path is
 * at, a node for each of the fact type's other roles, the one it goes on
 * by where the path then is; each projected node ticked, For the role it
 * is projected as. nil, and why, where the path is not plain. Ids are the
 * path's, so it reads the same each time. */
- (ORMStoredQuery *)ruleQueryWhyNot:(NSString **)why;

/* What a derivation is read from: the model's query, or its fact type's
 * NORMA rule. */
- (ORMStoredQuery *)derivationQueryIn:(ORMModel *)model whyNot:(NSString **)why;
@end

@interface ORMRole (ORMQuery)
/* A step of a query read from a rule, entered by the role: a node for
 * each other role. */
- (ORMQueryPart *)ruleStepWithId:(NSString *)identifier;
@end

@interface ORMQueryPart (ORMQuery)
/* The object type at a node of a query read from a rule. */
- (ORMObjectType *)ruleObjectTypeIn:(ORMModel *)model;

/* Every reference to a node of the tree, from one id to another. */
- (void)renameNode:(NSString *)from to:(NSString *)to;

/* The derivation's tree re-rooted at the node: each step on the way up
 * reversed, the node above going under it. Only a plain binary step
 * reverses: nil and why otherwise. */
- (ORMQueryPart *)rerootedIn:(ORMModel *)model whyNot:(NSString **)why;

/* How many of the tree's parts have the label. */
- (NSUInteger)usesOfLabel:(NSString *)label;

/* The tree's label, wherever it is, another: the same object for both. */
- (void)relabel:(NSString *)from to:(NSString *)to;

/* A derivation's node become the query's: the query's label, the rule's
 * nodes of the same label with it; the rule's own label kept only where
 * another of its nodes is the same object by it. */
- (void)mergeLabelOf:(ORMQueryPart *)theirs as:(NSString *)ours into:(ORMQueryPart *)into;

/* Whether the node's steps are alternatives. */
- (BOOL)combinesWithOr;

/* A derivation's tree made the query's own: fresh ids, its labels apart
 * from the query's, nothing it lists or sorts by but what the query's
 * nodes say. */
- (void)freshenFor:(NSString *)name round:(NSUInteger)round;

/* A derived subtype's rule grafted on the node, an instance of its
 * supertype: what the rule says of its root, said of the node, and its
 * steps the node's. Why not, where not. */
- (NSString *)graftRuleOf:(ORMObjectType *)subtype rule:(ORMStoredQuery *)rule name:(NSString *)name round:(NSUInteger)round;

/* "is Cost", from a node of its supertype, to a subtype derived by a
 * rule; or "is MeteredEvent", from a node of a subtype of it: no step,
 * the same object, the subtype's rule and what the query says of the
 * subtype said of the node. With not, maybe or a count, the rule's one
 * step carries it, where the rule is one step and the query says nothing
 * more of the subtype. Why not, where not. */
- (NSString *)expandSubtypeStepTo:(ORMObjectType *)subtype rule:(ORMStoredQuery *)rule name:(NSString *)name round:(NSUInteger)round model:(ORMModel *)model;

/* The subtype a part brings in that a rule derives and does not store: a
 * query's root of it, or a step to it from its supertype, or from a
 * subtype of it ("Each FillUp is a MeteredEvent": an asserted subtype of
 * a derived one is one by the rule). */
- (ORMObjectType *)derivedSubtypeIn:(ORMModel *)model;

/* The step through a derived fact type put as its derivation's path,
 * under the node it is from. nil when done; why otherwise. */
- (NSString *)expandThrough:(ORMFactType *)fact derivation:(ORMQuery *)derivation rule:(ORMStoredQuery *)rule round:(NSUInteger)round model:(ORMModel *)model;

/* Fresh ids for a copy of a part and all under it, what is under it
 * named by them; its labels kept, the same objects by them as before. */
- (void)freshenIdsForRound:(NSUInteger)round;

/* A step through a fact type partly derived and not stored: its facts
 * entered (the step as it is, kept, the rows stored) or derived (its
 * rule's path, beside it). Under a not, neither: each negated, both
 * holding. Else either: an or, where the node's steps are alternatives
 * already or this is its only one, and nothing under it listed or sorted
 * (the rule's side would list none of it). Why not, where not. */
- (NSString *)expandPartlyThrough:(ORMFactType *)fact derivation:(ORMQuery *)derivation rule:(ORMStoredQuery *)rule round:(NSUInteger)round model:(ORMModel *)model kept:(NSMutableSet *)kept;

/* How many of the tree's nodes are listed. */
- (NSUInteger)listedCount;

/* What makes listed nodes under the part one column across alternatives:
 * each one's object type and label. */
- (NSSet<NSString *> *)unionKeysUnder;

/* What a step says beyond going on to its node: nil for nothing (and),
 * else its operator ("Not", "Maybe"), or "Count" for a count or an
 * aggregate. */
- (NSString *)stepKind;

/* The steps on the way from the root down to the part that say more than
 * and (-stepKind). */
- (NSArray<ORMQueryPart *> *)qualifiedStepsAbove;

/* A node's object type and label, what makes two nodes one object; nil
 * for one with no label. */
- (NSString *)labelKey;

/* Alternatives that say a node of the same label, which no node but theirs
 * has: an object each finds, not one object of them all ("works at a
 * garage that keeps or services a car"). Each alternative's its own label,
 * where the alternatives do not list it on the way down plain steps (where
 * they do, the query's rows are theirs together: -unionVariantsBlocked:outer:).
 * Whether any was. */
- (BOOL)separateAlternativeLabels;

/* The first node whose steps are alternatives that list the same node (of
 * its object type, by its label) in two of them: their rows together are
 * the query's. Under a not, nothing is listed, and they are not. Under one
 * maybe, outer is that step's id: an object's row with none of what is
 * under it is the query's only where no alternative has one with some
 * (-[ORMQueryPlan outerColumns]). Under more, or a count, blocked says
 * why. nil for none. */
- (ORMQueryPart *)unionNodeBlocked:(NSString **)blocked outer:(NSString **)outer;

/* Where the part is in its tree: the index of each part on the way down. */
- (NSArray<NSNumber *> *)indexPath;

- (ORMQueryPart *)partAtIndexPath:(NSArray<NSNumber *> *)path;

/* The node of the tree by its id, not a step; nil for none. */
- (ORMQueryPart *)nodeWithId:(NSString *)identifier;

/* A step through a fact type derived by alternatives (-alternativeRulesFor:):
 * a copy of it for each, each put as its rule's path, the step kept beside
 * them for the facts entered where the fact type is partly derived. Without
 * a not, any holds: the node's steps alternatives, where they are already
 * or the step is its only one, nothing past it listed or sorted. Under a
 * not, none does: each negated, side by side. Why not, where not. */
- (NSString *)expandAlternativesThrough:(ORMFactType *)fact rules:(NSArray<ORMStoredQuery *> *)rules round:(NSUInteger)round model:(ORMModel *)model kept:(NSMutableSet *)kept;

/* Whether a step through a fact type derived by alternatives is gone
 * through by a query of its own for each (-expansionsIn:notes:depth:kept:), not in place
 * (-expandAlternativesThrough:rules:round:model:kept:): plainly, on a plain way down, where what is
 * past it is listed or sorted, or it is beside steps it is and-ed with. */
- (BOOL)splitsThrough:(ORMFactType *)fact;

/* Whether the node is the step's parent or above it. */
- (BOOL)isAbove:(ORMQueryPart *)step;
@end

#define Q ORMQueryNamespace

static NSArray<NSString *> *
ORMQueryComparisons(void)
{
	return @[ @"=", @"<>", @"<", @"<=", @">", @">=", @"in" ];
}

/* A list's values, as typed between its parentheses: each quoted (a
 * quote in it doubled) or not, comma separated; nil where it is no list. */
static NSArray<NSString *> *
ORMQueryListValues(NSString *text)
{
	NSMutableArray *values = [NSMutableArray array];
	NSUInteger i = 0, n = [text length];
	while (i < n) {
		while (i < n && [text characterAtIndex:i] == ' ') {
			i++;
		}
		if (i >= n) {
			return nil;
		}
		NSMutableString *value = [NSMutableString string];
		if ([text characterAtIndex:i] == '\'') {
			for (i++; i < n; i++) {
				unichar c = [text characterAtIndex:i];
				if (c == '\'' && i + 1 < n && [text characterAtIndex:i + 1] == '\'') {
					[value appendString:@"'"];
					i++;
				} else if (c == '\'') {
					i++;
					break;
				} else {
					[value appendFormat:@"%C", c];
				}
			}
		} else {
			for (; i < n && [text characterAtIndex:i] != ','; i++) {
				[value appendFormat:@"%C", [text characterAtIndex:i]];
			}
			[value setString:[value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]];
			if ([value length] == 0) {
				return nil;
			}
		}
		[values addObject:value];
		while (i < n && [text characterAtIndex:i] == ' ') {
			i++;
		}
		if (i < n && [text characterAtIndex:i] != ',') {
			return nil;
		}
		i++;
	}
	return [values count] > 0 ? values : nil;
}

/* The text with each {n} replaced by the nth replacement; one past them,
 * or NSNull, leaves it as it is. */
static NSString *
ORMRewritePlaceholders(NSString *text, NSArray *replacements)
{
	NSMutableString *out = [NSMutableString string];
	NSScanner *scanner = [NSScanner scannerWithString:text ?: @""];
	[scanner setCharactersToBeSkipped:nil];
	while (![scanner isAtEnd]) {
		NSString *chunk = nil;
		if ([scanner scanUpToString:@"{" intoString:&chunk]) {
			[out appendString:chunk];
		}
		if ([scanner isAtEnd]) {
			break;
		}
		NSUInteger at = [scanner scanLocation];
		NSInteger index = 0;
		[scanner setScanLocation:at + 1];
		if ([scanner scanInteger:&index] && [scanner scanString:@"}" intoString:NULL] && index >= 0) {
			id replacement = (NSUInteger)index < [replacements count] ? [replacements objectAtIndex:(NSUInteger)index] : nil;
			[out appendString:[replacement isKindOfClass:[NSString class]]
			                      ? replacement : [text substringWithRange:NSMakeRange(at, [scanner scanLocation] - at)]];
		} else {
			[out appendString:@"{"];
			[scanner setScanLocation:at + 1];
		}
	}
	return out;
}

#pragma mark The projection

/* As the XML names them. */
static NSArray<NSString *> *
ORMQueryAggregateNames(void)
{
	return @[ @"Count", @"Total", @"Average", @"Maximum", @"Minimum" ];
}

@interface ORMQuerySubschema ()
@property (nonatomic, readwrite, copy) NSArray<ORMFactType *> *factTypes;
@property (nonatomic, readwrite, copy) NSArray<ORMObjectType *> *objectTypes;
@property (nonatomic, readwrite, copy) NSArray<ORMConstraint *> *constraints;
@end

@implementation ORMQuerySubschema
@end

@interface ORMQueryNode ()
@property (nonatomic, readwrite, copy) NSString *identifier;
@property (nonatomic, readwrite, strong) ORMObjectType *objectType;
@property (nonatomic, readwrite, strong) ORMRole *role;
@property (nonatomic, readwrite, weak) ORMQueryStep *step;
@property (nonatomic, readwrite) BOOL isProjected;
@property (nonatomic, readwrite) ORMQueryFormPart formPart;
@property (nonatomic, readwrite) BOOL isGiven;
@property (nonatomic, readwrite, weak) ORMRole *derivedRole;
@property (nonatomic, readwrite, copy) NSString *comparison;
@property (nonatomic, readwrite, copy) NSString *value;
@property (nonatomic, readwrite, weak) ORMQueryNode *comparedNode;
@property (nonatomic, copy) NSString *comparedNodeId;
@property (nonatomic, readwrite, copy) NSString *label;
@property (nonatomic, readwrite, copy) NSArray<ORMQueryStep *> *steps;
@property (nonatomic, readwrite) BOOL combinesWithOr;
@property (nonatomic, readwrite) ORMQuerySort sortOrder;
@property (nonatomic, readwrite) BOOL isValue;
@property (nonatomic, readwrite, copy) NSString *name;
@property (nonatomic, readwrite, strong) ORMQueryExpression *expression;
@property (nonatomic, readwrite, weak) ORMQueryNode *valueOf;
@property (nonatomic, readwrite, copy) NSArray<ORMQueryNode *> *values;
@end

@interface ORMQueryStep ()
@property (nonatomic, readwrite, copy) NSString *identifier;
@property (nonatomic, readwrite) ORMQueryFormPart formPart;
@property (nonatomic, readwrite, strong) ORMFactType *factType;
@property (nonatomic, readwrite, strong) ORMRole *entryRole;
@property (nonatomic, readwrite, weak) ORMQueryNode *parent;
@property (nonatomic, readwrite) ORMQueryOperator operatorKind;
/* In a form's query: its steps down to a subtype are parts. */
@property (nonatomic) BOOL inForm;
@property (nonatomic, readwrite, copy) NSArray<ORMQueryNode *> *nodes;
@property (nonatomic, readwrite, copy) NSString *countComparison;
@property (nonatomic, readwrite) NSUInteger countValue;
@property (nonatomic, readwrite) ORMQueryAggregate aggregate;
@property (nonatomic, readwrite, weak) ORMQueryNode *aggregateNode;
@property (nonatomic, copy) NSString *aggregateNodeId;
@property (nonatomic, readwrite, copy) NSString *aggregateValue;
@property (nonatomic, readwrite, weak) ORMQueryNode *groupNode;
@property (nonatomic, copy) NSString *groupNodeId;
@property (nonatomic, readwrite) BOOL comparesAggregates;
@property (nonatomic, readwrite) ORMQueryAggregate comparedAggregate;
@property (nonatomic, readwrite, weak) ORMQueryNode *comparedGroupNode;
@property (nonatomic, copy) NSString *comparedGroupNodeId;
@end

@interface ORMQuery ()
@property (nonatomic, readwrite, copy) NSString *identifier;
@property (nonatomic, readwrite, copy) NSString *name;
@property (nonatomic, readwrite, strong) ORMQueryNode *root;
@property (nonatomic, readwrite) BOOL isComplete;
@property (nonatomic, readwrite) ORMQueryKind kind;
@property (nonatomic, readwrite) BOOL isDeontic;
@property (nonatomic, readwrite) ORMQueryCalculationFunction calculationFunction;
@property (nonatomic, readwrite, weak) ORMQueryNode *calculatedNode;
@property (nonatomic, readwrite, weak) ORMFactType *derivedFactType;
@property (nonatomic, readwrite, weak) ORMObjectType *derivedSubtype;
@property (nonatomic, readwrite, copy) NSArray<NSString *> *withFormIds;
/* Their names, as the model has them as the query is read. */
@property (nonatomic, copy) NSArray<NSString *> *withFormNames;
/* The same, the steps of kept gone through as they are. */
+ (ORMStoredQuery *)expansionOf:(ORMStoredQuery *)stored
                          model:(ORMModel *)model
                          notes:(NSMutableArray<NSString *> *)notes
                           kept:(NSSet<NSString *> *)kept;
- (ORMQueryNode *)nodeOf:(ORMQueryPart *)part type:(ORMObjectType *)type role:(ORMRole *)role model:(ORMModel *)model;
- (ORMQueryStep *)stepOf:(ORMQueryPart *)part parent:(ORMQueryNode *)parent model:(ORMModel *)model;
- (void)collect:(ORMQueryNode *)node into:(NSMutableArray *)nodes;
/* Each node's designation, by id; each designation's node, among the nodes
 * given, where it is one object. */
- (NSDictionary<NSString *, NSString *> *)designationsById;
- (NSDictionary<NSString *, NSString *> *)nodeIdsByDesignationAmong:(NSArray<ORMQueryNode *> *)nodes;
@end

/* The kinds and functions as the file names them. */
static NSArray<NSString *> *
ORMQueryKindNames(void)
{
	return @[ @"List", @"Constraint", @"Calculation", @"Derivation", @"Form" ];
}

static NSArray<NSString *> *
ORMCalculationFunctionNames(void)
{
	return @[ @"Value", @"Count", @"Total", @"Average", @"Maximum", @"Minimum" ];
}

#pragma mark As the document keeps it

@interface ORMQueryPart ()
+ (instancetype)partOf:(NSXMLElement *)element;
@end

@interface ORMStoredQuery ()
- (void)readElement:(NSXMLElement *)element;
- (ORMQueryPart *)partWithId:(NSString *)identifier step:(BOOL)isStep;
@end

/* A node's or a step's attributes, as the file names them, with the
 * values they hold: in the order a change writes them. */
static NSArray<NSArray<NSString *> *> *
ORMQueryPartAttributes(void)
{
	return @[
		@[ @"ref", @"ref" ], @[ @"Role", @"roleId" ], @[ @"Projected", @"projected" ], @[ @"Part", @"part" ],
		@[ @"Given", @"given" ], @[ @"For", @"forRole" ],
		@[ @"Comparison", @"comparison" ], @[ @"Value", @"value" ], @[ @"CompareTo", @"compareTo" ],
		@[ @"Label", @"label" ], @[ @"Combine", @"combine" ], @[ @"Sort", @"sort" ], @[ @"Operator", @"operatorName" ],
		@[ @"Count", @"countComparison" ], @[ @"CountValue", @"countValueText" ], @[ @"Aggregate", @"aggregateName" ],
		@[ @"AggregateNode", @"aggregateNodeId" ], @[ @"GroupNode", @"groupNodeId" ],
		@[ @"CompareAggregate", @"compareAggregate" ], @[ @"CompareGroupNode", @"compareGroupNode" ],
		@[ @"Name", @"name" ], @[ @"Expression", @"expression" ]
	];
}

static NSArray<NSArray<NSString *> *> *
ORMStoredQueryAttributes(void)
{
	return @[ @[ @"Name", @"name" ], @[ @"Kind", @"kind" ], @[ @"Modality", @"modality" ], @[ @"Function", @"function" ],
		      @[ @"Of", @"of" ], @[ @"With", @"with" ] ];
}

/* A value as ORMBoolAttribute reads it. */
static BOOL
ORMBoolValue(NSString *value, BOOL fallback)
{
	return value == nil ? fallback : ([value caseInsensitiveCompare:@"true"] == NSOrderedSame || [value isEqualToString:@"1"]);
}

@implementation ORMQueryPart
{
	__weak ORMQueryPart *_parent;
}

- (instancetype)init
{
	if ((self = [super init])) {
		_parts = @[];
	}
	return self;
}

- (void)setParts:(NSArray<ORMQueryPart *> *)parts
{
	for (ORMQueryPart *part in _parts) {
		part->_parent = nil;
	}
	_parts = [parts copy] ?: @[];
	for (ORMQueryPart *part in _parts) {
		part->_parent = self;
	}
}

- (ORMQueryPart *)parent
{
	return _parent;
}

- (NSUInteger)index
{
	return [_parent.parts indexOfObjectIdenticalTo:self];
}

- (NSArray<ORMQueryPart *> *)steps
{
	NSMutableArray *steps = [NSMutableArray array];
	for (ORMQueryPart *part in _parts) {
		if (part.isStep) {
			[steps addObject:part];
		}
	}
	return steps;
}

- (NSArray<ORMQueryPart *> *)nodes
{
	NSMutableArray *nodes = [NSMutableArray array];
	for (ORMQueryPart *part in _parts) {
		if (!part.isStep && !part.isValue) {
			[nodes addObject:part];
		}
	}
	return nodes;
}

- (NSArray<ORMQueryPart *> *)values
{
	NSMutableArray *values = [NSMutableArray array];
	for (ORMQueryPart *part in _parts) {
		if (part.isValue) {
			[values addObject:part];
		}
	}
	return values;
}

- (void)addPart:(ORMQueryPart *)part
{
	[self insertPart:part atIndex:[_parts count]];
}

- (void)insertPart:(ORMQueryPart *)part atIndex:(NSUInteger)index
{
	[part detach];
	NSMutableArray *parts = [_parts mutableCopy];
	[parts insertObject:part atIndex:MIN(index, [parts count])];
	self.parts = parts;
}

- (void)detach
{
	if (_parent != nil) {
		_parent.parts = ORMWithout(_parent.parts, self);
	}
}

- (void)collect:(NSMutableArray *)into
{
	[into addObject:self];
	for (ORMQueryPart *part in _parts) {
		[part collect:into];
	}
}

- (NSArray<ORMQueryPart *> *)tree
{
	NSMutableArray *tree = [NSMutableArray array];
	[self collect:tree];
	return tree;
}

- (BOOL)isEqualToPart:(ORMQueryPart *)other
{
	if (other == nil || !ORMSameState(self.identifier, other.identifier) || self.isStep != other.isStep
	    || self.isValue != other.isValue || [_parts count] != [other.parts count]) {
		return NO;
	}
	for (NSArray *attribute in ORMQueryPartAttributes()) {
		if (!ORMSameState([self valueForKey:[attribute lastObject]], [other valueForKey:[attribute lastObject]])) {
			return NO;
		}
	}
	for (NSUInteger i = 0; i < [_parts count]; i++) {
		if (![[_parts objectAtIndex:i] isEqualToPart:[other.parts objectAtIndex:i]]) {
			return NO;
		}
	}
	return YES;
}

- (id)copyWithZone:(NSZone *)zone
{
	ORMQueryPart *copy = [[ORMQueryPart allocWithZone:zone] init];
	copy.identifier = self.identifier;
	copy.isStep = self.isStep;
	copy.isValue = self.isValue;
	for (NSArray *attribute in ORMQueryPartAttributes()) {
		[copy setValue:[self valueForKey:[attribute lastObject]] forKey:[attribute lastObject]];
	}
	NSMutableArray *parts = [NSMutableArray array];
	for (ORMQueryPart *part in _parts) {
		[parts addObject:[part copy]];
	}
	copy.parts = parts;
	return copy;
}

+ (instancetype)partOf:(NSXMLElement *)element
{
	ORMQueryPart *part = [[ORMQueryPart alloc] init];
	part.identifier = ORMAttribute(element, @"id");
	part.isStep = [[element localName] isEqualToString:@"Step"];
	part.isValue = [[element localName] isEqualToString:@"Value"];
	for (NSArray *attribute in ORMQueryPartAttributes()) {
		[part setValue:ORMAttribute(element, [attribute firstObject]) forKey:[attribute lastObject]];
	}
	NSMutableArray *parts = [NSMutableArray array];
	for (NSXMLElement *child in part.isValue ? @[] : ORMChildren(element, Q, part.isStep ? @"Node" : @"Step")) {
		[parts addObject:[self partOf:child]];
	}
	/* A node's value nodes, after its steps. */
	for (NSXMLElement *child in part.isStep || part.isValue ? @[] : ORMChildren(element, Q, @"Value")) {
		[parts addObject:[self partOf:child]];
	}
	part.parts = parts;
	return part;
}

@end

@implementation ORMStoredQuery

- (void)takeStateOf:(ORMElement *)element
{
	ORMStoredQuery *other = (ORMStoredQuery *)element;
	[super takeStateOf:element];
	_kind = ORMStateCopy(other->_kind);
	_modality = ORMStateCopy(other->_modality);
	_function = ORMStateCopy(other->_function);
	_of = ORMStateCopy(other->_of);
	_with = ORMStateCopy(other->_with);
	_root = [other->_root copy];
}

- (BOOL)hasStateOf:(ORMElement *)element
{
	ORMStoredQuery *other = (ORMStoredQuery *)element;
	return [super hasStateOf:element]
		&& ORMSameState(_kind, other->_kind)
		&& ORMSameState(_modality, other->_modality)
		&& ORMSameState(_function, other->_function)
		&& ORMSameState(_of, other->_of)
		&& ORMSameState(_with, other->_with)
		&& (_root == other->_root || [_root isEqualToPart:other->_root]);
}

- (void)readElement:(NSXMLElement *)element
{
	self.name = ORMAttribute(element, @"Name");
	self.kind = ORMAttribute(element, @"Kind");
	self.modality = ORMAttribute(element, @"Modality");
	self.function = ORMAttribute(element, @"Function");
	self.of = ORMAttribute(element, @"Of");
	self.with = ORMAttribute(element, @"With");
	self.noteText = ORMChildText(element, Q, @"Note");
	NSXMLElement *root = ORMChild(element, Q, @"Node");
	self.root = root != nil ? [ORMQueryPart partOf:root] : nil;
}

- (id)copyWithZone:(NSZone *)zone
{
	ORMStoredQuery *copy = [[ORMStoredQuery allocWithZone:zone] init];
	copy.identifier = self.identifier;
	copy.name = self.name;
	copy.kind = self.kind;
	copy.modality = self.modality;
	copy.function = self.function;
	copy.of = self.of;
	copy.with = self.with;
	copy.noteText = self.noteText;
	copy.root = [self.root copy];
	return copy;
}

/* The query's part of the id, and what kind it is. */
- (ORMQueryPart *)partWithId:(NSString *)identifier step:(BOOL)isStep
{
	for (ORMQueryPart *part in identifier != nil ? [self.root tree] : @[]) {
		if (part.isStep == isStep && [part.identifier isEqualToString:identifier]) {
			return part;
		}
	}
	return nil;
}

@end

@implementation ORMModel (ORMQueryReading)

- (ORMStoredQuery *)storedQueryWithId:(NSString *)identifier
{
	for (ORMStoredQuery *each in self.storedQueries) {
		if ([each.identifier isEqualToString:identifier]) {
			return each;
		}
	}
	return nil;
}

- (ORMQueryPart *)storedQueryPartWithId:(NSString *)identifier step:(BOOL)isStep
{
	for (ORMStoredQuery *query in identifier != nil ? self.storedQueries : @[]) {
		ORMQueryPart *part = [query partWithId:identifier step:isStep];
		if (part != nil) {
			return part;
		}
	}
	return nil;
}

- (ORMStoredQuery *)storedQueryOfPart:(ORMQueryPart *)part
{
	ORMQueryPart *top = part;
	while ([top parent] != nil) {
		top = [top parent];
	}
	for (ORMStoredQuery *query in part != nil ? self.storedQueries : @[]) {
		if (query.root == top) {
			return query;
		}
	}
	return nil;
}

- (ORMStoredQuery *)storedDerivationOf:(NSString *)identifier
{
	for (ORMStoredQuery *each in identifier != nil ? self.storedQueries : @[]) {
		if ([each.kind isEqualToString:@"Derivation"] && [each.of isEqualToString:identifier]) {
			return each;
		}
	}
	return nil;
}

- (void)readQueries
{
	NSMutableArray *queries = [NSMutableArray array];
	for (NSXMLElement *element in ORMChildren(ORMChild([self.document rootElement], Q, @"Queries"), Q, @"Query")) {
		ORMStoredQuery *query = [self element:[ORMStoredQuery class] for:element];
		[query readElement:element];
		[queries addObject:query];
		[self registerElement:query];
	}
	self.storedQueries = queries;
}

@end

/* The element's attributes as the object's values, where they differ. */
static void
ORMWriteValues(NSXMLElement *element, id object, NSArray<NSArray<NSString *> *> *attributes)
{
	for (NSArray *attribute in attributes) {
		NSString *value = [object valueForKey:[attribute lastObject]];
		NSString *was = ORMAttribute(element, [attribute firstObject]);
		if (value != was && ![value isEqualToString:was]) {
			ORMSetAttribute(element, [attribute firstObject], value);
		}
	}
}

/* The parent's children of the kind as the parts: one the parts do not
 * have goes, one they have stays where it is, a new one after them. */
static void
ORMWriteParts(NSXMLDocument *document, NSXMLElement *parent, NSArray<ORMQueryPart *> *parts, NSString *local)
{
	NSMutableDictionary *byId = [NSMutableDictionary dictionary];
	NSMutableArray *unnamed = [NSMutableArray array];
	for (ORMQueryPart *part in parts) {
		if (part.identifier != nil) {
			[byId setObject:part forKey:part.identifier];
		} else {
			[unnamed addObject:part];
		}
	}
	NSMutableDictionary *elements = [NSMutableDictionary dictionary];
	NSMutableArray *unnamedElements = [NSMutableArray array];
	for (NSXMLElement *child in ORMChildren(parent, Q, local)) {
		NSString *identifier = ORMAttribute(child, @"id");
		if (identifier != nil && [byId objectForKey:identifier] != nil && [elements objectForKey:identifier] == nil) {
			[elements setObject:child forKey:identifier];
		} else if (identifier == nil && [unnamedElements count] < [unnamed count]) {
			[unnamedElements addObject:child];
		} else {
			ORMDetach(child);
		}
	}
	for (ORMQueryPart *part in parts) {
		NSXMLElement *child = nil;
		if (part.identifier != nil) {
			child = [elements objectForKey:part.identifier];
		} else {
			NSUInteger index = [unnamed indexOfObjectIdenticalTo:part];
			child = index < [unnamedElements count] ? [unnamedElements objectAtIndex:index] : nil;
		}
		if (child == nil) {
			child = ORMNewElement(document, Q, local);
			if (part.identifier != nil) {
				ORMSetAttribute(child, @"id", part.identifier);
			}
			ORMAddChild(parent, child);
		}
		ORMWriteValues(child, part, ORMQueryPartAttributes());
		if (part.isStep) {
			ORMWriteParts(document, child, part.parts, @"Node");
		} else if (!part.isValue) {
			ORMWriteParts(document, child, [part steps], @"Step");
			ORMWriteParts(document, child, [part values], @"Value");
		}
	}
}

@implementation ORMNormaWriter (ORMQueries)

- (void)writeStoredQuery:(ORMStoredQuery *)query
{
	NSXMLDocument *document = [self.model.modelElement rootDocument];
	NSXMLElement *element = [self placed:query];
	if (element == nil) {
		NSXMLElement *root = [document rootElement];
		NSXMLElement *container = ORMChild(root, Q, @"Queries");
		if (container == nil) {
			container = ORMNewElement(document, Q, @"Queries");
			ORMAddChild(root, container);
		}
		element = ORMNewElementWithId(document, Q, @"Query", query.identifier);
		ORMAddChild(container, element);
		query.element = element;
	}
	ORMWriteValues(element, query, ORMStoredQueryAttributes());
	/* Its note, first: the comment said before it. */
	NSXMLElement *note = ORMChild(element, Q, @"Note");
	if ([query.noteText length] == 0) {
		ORMDetach(note);
	} else if (note == nil) {
		note = ORMNewElement(document, Q, @"Note");
		ORMSetText(note, query.noteText);
		ORMInsertChildAt(element, note, 0);
	} else if (![[note stringValue] isEqualToString:query.noteText]) {
		ORMSetText(note, query.noteText);
	}
	ORMWriteParts(document, element, query.root != nil ? @[ query.root ] : @[], @"Node");
	/* A derivation's rule is the query, written as NORMA's path. */
	if ([query.kind isEqualToString:@"Derivation"] && query.of != nil) {
		[self writeDerivationOf:query.of];
	}
}

@end

@implementation ORMQueryNode

- (NSArray<NSString *> *)comparedValues
{
	if (self.value == nil) {
		return @[];
	}
	return [self.comparison isEqualToString:@"in"] ? ORMQueryListValues(self.value) ?: @[] : @[ self.value ];
}

- (BOOL)isNumeric
{
	ORMObjectType *type = [self.objectType valueType];
	return [type.dataType isNumeric];
}

- (NSString *)designation
{
	if (self.isValue) {
		return self.name ?: @"?";
	}
	return [NSString stringWithFormat:@"%@%@", self.objectType.name ?: @"?", self.label ?: @""];
}


/* The node above: the one its step is from, or a value node's node. */
- (ORMQueryNode *)nodeAbove
{
	return self.step.parent ?: self.valueOf;
}

/* The expression said, read among the query's nodes before the point (the
 * first n of its nodes), and the value type it is of: the one given, or the
 * first node it uses'. nil and why where it is none, uses a node not
 * before it, does arithmetic of what is not a number, or is of a type that
 * is no value type. */
- (BOOL)isAtOrAbove:(ORMQueryNode *)below
{
	for (ORMQueryNode *at = below; at != nil; at = [at nodeAbove]) {
		if (at == self) {
			return YES;
		}
	}
	return NO;
}
@end

@implementation ORMQueryStep

- (BOOL)isSubtyping
{
	return self.factType.kind == ORMFactTypeSubtype;
}

- (BOOL)isFormPart
{
	return self.inForm && [self isSubtyping] && self.entryRole.isSupertypeMetaRole;
}

- (ORMQueryOperator)readOperator
{
	if (!self.inForm || self.operatorKind != ORMQueryAnd || self.countComparison != nil) {
		return self.operatorKind;
	}
	for (ORMQueryStep *step = self; step != nil; step = step.parent.step) {
		if ([step isFormPart]) {
			return ORMQueryMaybe;
		}
	}
	return self.operatorKind;
}

@end

@implementation ORMQuery

+ (NSArray<ORMQuery *> *)queriesInModel:(ORMModel *)model
{
	NSMutableArray *queries = [NSMutableArray array];
	for (ORMStoredQuery *stored in model.storedQueries) {
		ORMQuery *query = [self queryOf:stored model:model];
		if (query != nil) {
			[queries addObject:query];
		}
	}
	return queries;
}

+ (ORMQuery *)queryWithId:(NSString *)identifier inModel:(ORMModel *)model
{
	for (ORMQuery *query in [self queriesInModel:model]) {
		if ([query.identifier isEqualToString:identifier]) {
			return query;
		}
	}
	return nil;
}

+ (ORMQuery *)derivationOfSubtype:(ORMObjectType *)subtype inModel:(ORMModel *)model
{
	for (ORMQuery *query in [self queriesInModel:model]) {
		if (query.kind == ORMQueryDerivation && [query.derivedSubtype.identifier isEqualToString:subtype.identifier]) {
			return query;
		}
	}
	return nil;
}

+ (ORMQuery *)derivationOf:(ORMFactType *)factType inModel:(ORMModel *)model
{
	for (ORMQuery *query in [self queriesInModel:model]) {
		if (query.kind == ORMQueryDerivation && [query.derivedFactType.identifier isEqualToString:factType.identifier]) {
			return query;
		}
	}
	return nil;
}

/* A part of a query read from a rule, kept out of the model. */
static ORMQueryPart *
ORMRulePart(BOOL isStep, NSString *identifier)
{
	ORMQueryPart *part = [[ORMQueryPart alloc] init];
	part.isStep = isStep;
	part.identifier = identifier;
	return part;
}

+ (NSArray<ORMQuery *> *)derivationsInModel:(ORMModel *)model
{
	NSMutableArray *derivations = [NSMutableArray array];
	NSMutableSet *derived = [NSMutableSet set];
	for (ORMQuery *query in [self queriesInModel:model]) {
		if (query.kind == ORMQueryDerivation && query.derivedFactType != nil) {
			[derivations addObject:query];
			[derived addObject:query.derivedFactType.identifier];
		}
	}
	for (ORMFactType *fact in model.factTypes) {
		NSString *why = nil;
		ORMStoredQuery *stored = fact.isDerived && ![derived containsObject:fact.identifier]
			&& [[fact derivationRule].paths count] > 0 ? [fact ruleQueryWhyNot:&why] : nil;
		if (stored != nil) {
			[derivations addObject:[self queryOf:stored model:model]];
		}
	}
	return derivations;
}

+ (NSArray<ORMRole *> *)partRolesOf:(ORMObjectType *)player
{
	NSArray *roles = player.kind == ORMValueType ? nil : [player.preferredIdentifier allRoles];
	return [roles count] > 1 ? roles : nil;
}

/* The nodes listed, a labelled one once: where alternatives list the same
 * node (of its object type, by its label), its first (docs/QUERIES.md,
 * Alternatives that list one node). */
- (NSArray<ORMQueryNode *> *)distinctProjectedNodes
{
	NSMutableArray *distinct = [NSMutableArray array];
	NSMutableSet *seen = [NSMutableSet set];
	for (ORMQueryNode *node in [self projectedNodes]) {
		NSString *key = [node.label length] > 0 ? [NSString stringWithFormat:@"%p %@", node.objectType, node.label] : nil;
		if (key != nil && [seen containsObject:key]) {
			continue;
		}
		if (key != nil) {
			[seen addObject:key];
		}
		[distinct addObject:node];
	}
	return distinct;
}

- (NSArray<NSArray<ORMQueryNode *> *> *)derivedColumnGroups
{
	NSArray *roles = [self.derivedFactType visibleRoles];
	NSArray *projected = [self distinctProjectedNodes];
	NSMutableArray *groups = [NSMutableArray array];
	NSUInteger at = 0;
	for (ORMRole *role in roles) {
		NSArray *parts = [ORMQuery partRolesOf:role.player];
		/* A node of the player itself, though it has parts. */
		ORMQueryNode *next = at < [projected count] ? [projected objectAtIndex:at] : nil;
		if (parts != nil && !next.isValue && (next.objectType == role.player || [next.objectType isSubtypeOf:role.player])) {
			parts = nil;
		}
		if (parts == nil) {
			if (at >= [projected count]) {
				return nil;
			}
			ORMQueryNode *column = [projected objectAtIndex:at++];
			BOOL fits = column.isValue ? (column.objectType == role.player || column.objectType == [role.player valueType])
			                           : column.objectType == role.player || [column.objectType isSubtypeOf:role.player];
			if (!fits) {
				return nil;
			}
			[groups addObject:@[ column ]];
			continue;
		}
		/* The next as many columns, each the part its type is, in the
		 * identifier's order (a computed part comes after the steps). */
		if (at + [parts count] > [projected count]) {
			return nil;
		}
		NSMutableArray *taken = [[projected subarrayWithRange:NSMakeRange(at, [parts count])] mutableCopy];
		at += [parts count];
		NSMutableArray *group = [NSMutableArray array];
		for (ORMRole *part in parts) {
			ORMQueryNode *found = nil;
			for (ORMQueryNode *node in taken) {
				found = found ?: ([node isOfPart:part] ? node : nil);
			}
			if (found == nil) {
				return nil;
			}
			[taken removeObjectIdenticalTo:found];
			[group addObject:found];
		}
		[groups addObject:group];
	}
	return at == [projected count] ? groups : nil;
}

- (NSArray<ORMQueryNode *> *)derivedColumns
{
	NSArray *roles = [self.derivedFactType visibleRoles];
	NSArray *projected = [self distinctProjectedNodes];
	if ([roles count] == 0 || [projected count] != [roles count]) {
		return nil;
	}
	NSMutableArray *columns = [NSMutableArray array];
	for (NSUInteger i = 0; i < [roles count]; i++) {
		ORMQueryNode *column = nil;
		for (ORMQueryNode *node in projected) {
			ORMRole *role = node.derivedRole ?: [roles objectAtIndex:[projected indexOfObject:node]];
			column = role == [roles objectAtIndex:i] ? (column != nil ? (id)[NSNull null] : node) : column;
		}
		if (column == nil || (id)column == [NSNull null]) {
			return nil;
		}
		/* A value node, of what the role's player's values are. */
		ORMObjectType *player = [[roles objectAtIndex:i] player];
		if (column.isValue && column.objectType != player && column.objectType != [player valueType]) {
			return nil;
		}
		[columns addObject:column];
	}
	return columns;
}

#pragma mark Derived fact types expanded

/* What a step says beyond its fact type and role: how it goes on. */
static NSArray<NSString *> *
ORMStepQualifiers(void)
{
	return @[ @"operatorName", @"countComparison", @"countValueText", @"aggregateName", @"aggregateNodeId", @"groupNodeId", @"compareGroupNode",
	          @"compareAggregate" ];
}

/* The values that name another node of the query. */
static NSArray<NSString *> *
ORMNodeReferences(void)
{
	return @[ @"compareTo", @"compareGroupNode", @"groupNodeId", @"aggregateNodeId" ];
}

/* Where the role with the identifier is among the roles. */
static NSUInteger
ORMIndexOfRole(NSArray<ORMRole *> *roles, NSString *identifier)
{
	for (NSUInteger i = 0; i < [roles count]; i++) {
		if ([[[roles objectAtIndex:i] identifier] isEqualToString:identifier]) {
			return i;
		}
	}
	return NSNotFound;
}

/* The model's stored form of the query: by its id, or a derivation read
 * from NORMA's rule again; nil for none. */
- (ORMStoredQuery *)storedInModel:(ORMModel *)model
{
	ORMStoredQuery *stored = [model storedQueryWithId:self.identifier];
	/* A query read from NORMA's rule is not in the model: read again. */
	if (stored == nil && self.kind == ORMQueryDerivation && self.derivedFactType != nil) {
		NSString *unread = nil;
		stored = [self.derivedFactType derivationQueryIn:model whyNot:&unread];
	}
	return stored;
}

- (NSArray<ORMQuery *> *)variantsInModel:(ORMModel *)model notes:(NSMutableArray<NSString *> *)notes
{
	return [self variantsInModel:model notes:notes outerJoin:NULL];
}

- (NSArray<ORMQuery *> *)variantsInModel:(ORMModel *)model
                                   notes:(NSMutableArray<NSString *> *)notes
                               outerJoin:(NSString **)outerJoin
{
	ORMStoredQuery *stored = [self storedInModel:model];
	if (stored == nil) {
		return @[ self ];
	}
	NSArray *expansions = [stored expansionsIn:model notes:notes depth:0 kept:[NSSet set]];
	if (expansions == nil) {
		return nil;
	}
	NSMutableArray *variants = [NSMutableArray array];
	NSString *outer = nil;
	ORMStoredQuery *expanded = nil;
	for (ORMStoredQuery *each in expansions) {
		expanded = each;
		ORMStoredQuery *separated = [expanded copy];
		if ([separated.root separateAlternativeLabels]) {
			expanded = separated;
		}
		NSString *blocked = nil;
		NSArray *theirs = [expanded unionVariantsBlocked:&blocked outer:&outer];
		if (theirs == nil) {
			[notes addObject:blocked];
			return nil;
		}
		[variants addObjectsFromArray:theirs];
	}
	if (outerJoin != NULL) {
		*outerJoin = [variants count] > 1 ? outer : nil;
	}
	if ([variants count] == 1) {
		return @[ expanded == stored ? self : [ORMQuery queryOf:expanded model:model] ];
	}
	NSMutableArray *queries = [NSMutableArray array];
	for (ORMStoredQuery *variant in variants) {
		[queries addObject:[ORMQuery queryOf:variant model:model]];
	}
	return queries;
}

- (ORMQuery *)expandedInModel:(ORMModel *)model notes:(NSMutableArray<NSString *> *)notes
{
	ORMStoredQuery *stored = [self storedInModel:model];
	if (stored == nil) {
		return self;
	}
	ORMStoredQuery *expanded = [ORMQuery expansionOf:stored model:model notes:notes];
	if (expanded == nil) {
		return nil;
	}
	return expanded == stored ? self : [ORMQuery queryOf:expanded model:model];
}

+ (ORMStoredQuery *)expansionOf:(ORMStoredQuery *)stored model:(ORMModel *)model notes:(NSMutableArray<NSString *> *)notes
{
	return [self expansionOf:stored model:model notes:notes kept:[NSSet set]];
}

+ (ORMStoredQuery *)expansionOf:(ORMStoredQuery *)stored
                          model:(ORMModel *)model
                          notes:(NSMutableArray<NSString *> *)notes
                           kept:(NSSet<NSString *> *)given
{
	ORMStoredQuery *copy = nil;
	/* The steps through a partly derived fact type kept for its facts
	 * entered: gone through as they are. */
	NSMutableSet *kept = [NSMutableSet setWithSet:given];
	for (NSUInteger round = 1;; round++) {
		ORMQueryPart *step = nil;
		ORMFactType *fact = nil;
		for (ORMQueryPart *each in [(copy ?: stored).root tree]) {
			ORMFactType *through = each.isStep && ![kept containsObject:each.identifier] ? [model elementWithId:each.ref] : nil;
			if ([through isKindOfClass:[ORMFactType class]] && through.isDerived && ![through derivationRule].isStored) {
				step = each;
				fact = through;
				break;
			}
		}
		/* A subtype a rule derives: its rule, where it is met. */
		ORMQueryPart *subtyped = nil;
		ORMObjectType *subtype = nil;
		for (ORMQueryPart *each in step == nil ? [(copy ?: stored).root tree] : @[]) {
			subtype = [each derivedSubtypeIn:model];
			if (subtype != nil) {
				subtyped = each;
				break;
			}
		}
		if (subtyped != nil) {
			ORMQuery *derivation = [ORMQuery derivationOfSubtype:subtype inModel:model];
			ORMStoredQuery *rule = [model storedQueryWithId:derivation.identifier];
			NSString *why = nil;
			if ([subtype derivationRule].isPartial) {
				why = [NSString stringWithFormat:@"%@ is partly derived and not stored: queries do not go through it yet.",
				                                 subtype.name];
			} else if (rule == nil) {
				why = [NSString stringWithFormat:@"%@ is derived by its rule's words alone, which queries cannot run.",
				                                 subtype.name];
			} else if (round > 16) {
				why = [NSString stringWithFormat:@"%@ is derived through itself, which queries do not run.", subtype.name];
			}
			if (why == nil) {
				if (copy == nil) {
					copy = [stored copy];
					for (ORMQueryPart *each in [copy.root tree]) {
						subtyped = [each.identifier isEqualToString:subtyped.identifier] ? each : subtyped;
					}
				}
				if (subtyped.isStep) {
					why = [subtyped expandSubtypeStepTo:subtype rule:rule name:derivation.name round:round model:model];
				} else {
					/* A query of the subtype: of its rule's root, the supertype. */
					copy.root.ref = rule.root.ref;
					why = [copy.root graftRuleOf:subtype rule:rule name:derivation.name round:round];
				}
			}
			if (why != nil) {
				[notes addObject:why];
				return nil;
			}
			continue;
		}
		if (step == nil) {
			break;
		}
		NSString *what = [fact displayText];
		NSString *unplain = nil;
		ORMStoredQuery *rule = [fact derivationQueryIn:model whyNot:&unplain];
		ORMQuery *derivation = rule != nil ? [ORMQuery queryOf:rule model:model] : nil;
		NSString *why = nil;
		if (rule == nil) {
			why = [NSString stringWithFormat:@"\"%@\" is derived by NORMA's rule, which queries cannot run: %@.", what,
			                                 unplain ?: @"it has no path"];
		} else if (round > 16) {
			why = [NSString stringWithFormat:@"\"%@\" is derived through itself, which queries do not run.", what];
		}
		if (why == nil) {
			if (copy == nil) {
				copy = [stored copy];
				/* The step found again in the copy. */
				for (ORMQueryPart *each in [copy.root tree]) {
					step = [each.identifier isEqualToString:step.identifier] ? each : step;
				}
			}
			NSArray *alternatives = [rule alternativeRulesFor:fact];
			if (alternatives != nil) {
				why = [step expandAlternativesThrough:fact rules:alternatives round:round model:model kept:kept];
			} else {
				why = [fact derivationRule].isPartial ? [step expandPartlyThrough:fact derivation:derivation rule:rule round:round model:model kept:kept]
				                                      : [step expandThrough:fact derivation:derivation rule:rule round:round model:model];
			}
		}
		if (why != nil) {
			[notes addObject:why];
			return nil;
		}
	}
	return copy ?: stored;
}

+ (ORMQuery *)queryOf:(ORMStoredQuery *)stored model:(ORMModel *)model
{
	ORMQuery *query = [[ORMQuery alloc] init];
	query.identifier = stored.identifier;
	query.name = stored.name ?: @"Query";
	query.isComplete = YES;
	NSUInteger kind = [ORMQueryKindNames() indexOfObject:stored.kind ?: @"List"];
	query.kind = kind != NSNotFound ? (ORMQueryKind)kind : ORMQueryList;
	query.isDeontic = query.kind == ORMQueryConstraint && [stored.modality isEqualToString:@"Deontic"];
	NSUInteger function = [ORMCalculationFunctionNames() indexOfObject:stored.function ?: @"Value"];
	query.calculationFunction = function != NSNotFound ? (ORMQueryCalculationFunction)function : ORMCalculationValue;
	if (query.kind == ORMQueryDerivation) {
		id derived = [model elementWithId:stored.of];
		query.derivedFactType = [derived isKindOfClass:[ORMFactType class]] ? derived : nil;
		query.derivedSubtype = [derived isKindOfClass:[ORMObjectType class]] ? derived : nil;
	}
	query.withFormIds = query.kind == ORMQueryForm && [stored.with length] > 0
		? [stored.with componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] : @[];
	NSMutableArray *withNames = [NSMutableArray array];
	for (NSString *formId in query.withFormIds) {
		[withNames addObject:[model storedQueryWithId:formId].name ?: formId];
	}
	query.withFormNames = withNames;
	ORMQueryPart *rootPart = stored.root;
	ORMObjectType *type = [model elementWithId:rootPart.ref];
	if (![type isKindOfClass:[ORMObjectType class]]) {
		query.isComplete = NO;
		return query;
	}
	query.root = [query nodeOf:rootPart type:type role:nil model:model];
	[query dropValuesUsingWhatIsGone];
	/* What a condition compares with, now every node is read. */
	NSArray *nodes = [query nodes];
	NSString *of = query.kind == ORMQueryCalculation ? stored.of : nil;
	for (ORMQueryNode *node in of != nil ? nodes : @[]) {
		if ([node.identifier isEqualToString:of]) {
			query.calculatedNode = node;
		}
	}
	for (ORMQueryNode *node in nodes) {
		for (ORMQueryNode *other in node.comparedNodeId != nil ? nodes : @[]) {
			if ([other.identifier isEqualToString:node.comparedNodeId]) {
				node.comparedNode = other;
			}
		}
		/* What each step aggregates: its own node unless it says; and for
		 * what, its parent unless it says. */
		for (ORMQueryStep *step in node.steps) {
			step.aggregateNode = [step.nodes firstObject];
			step.groupNode = step.parent;
			for (ORMQueryNode *other in nodes) {
				if ([other.identifier isEqualToString:step.aggregateNodeId ?: @""]) {
					step.aggregateNode = other;
				}
				if ([other.identifier isEqualToString:step.groupNodeId ?: @""]) {
					step.groupNode = other;
				}
				if ([other.identifier isEqualToString:step.comparedGroupNodeId ?: @""]) {
					step.comparedGroupNode = other;
				}
			}
			step.comparesAggregates = step.comparesAggregates && step.comparedGroupNode != nil;
		}
		/* What it was compared with is gone: so is the condition. */
		if (node.comparedNodeId != nil && node.comparedNode == nil) {
			node.comparison = nil;
			query.isComplete = NO;
		}
	}
	return query;
}

/* A value node uses only nodes before it, in outline order: one using a
 * node that is gone, or one after it, is left out. */
- (void)dropValuesUsingWhatIsGone
{
	NSMutableSet *before = [NSMutableSet set];
	for (ORMQueryNode *node in [self nodes]) {
		if (node.isValue) {
			BOOL known = YES;
			for (NSString *used in [node.expression nodeIds]) {
				known = known && [before containsObject:used];
			}
			if (!known) {
				node.valueOf.values = ORMWithout(node.valueOf.values, node);
				self.isComplete = NO;
				continue;
			}
		}
		[before addObject:node.identifier ?: @""];
	}
}

- (ORMQueryNode *)nodeOf:(ORMQueryPart *)part type:(ORMObjectType *)type role:(ORMRole *)role model:(ORMModel *)model
{
	ORMQueryNode *node = [[ORMQueryNode alloc] init];
	node.identifier = part.identifier;
	node.objectType = type;
	node.role = role;
	node.isProjected = ORMBoolValue(part.projected, NO);
	if (self.kind == ORMQueryForm) {
		/* A form's read lists what is entered and what is shown. */
		node.formPart = [part.part isEqualToString:@"Entered"] ? ORMFormPartEntered
			: [part.part isEqualToString:@"Shown"] ? ORMFormPartShown : ORMFormPartNone;
		node.isProjected = node.formPart != ORMFormPartNone;
		node.isGiven = ORMBoolValue(part.given, NO);
	}
	ORMRole *derived = [model elementWithId:part.forRole ?: @""];
	node.derivedRole = [derived isKindOfClass:[ORMRole class]] ? derived : nil;
	node.comparison = part.comparison;
	node.value = part.value;
	node.comparedNodeId = part.compareTo;
	node.label = [part.label length] > 0 ? part.label : nil;
	node.combinesWithOr = [part.combine isEqualToString:@"Or"];
	node.sortOrder = [part.sort isEqualToString:@"Ascending"] ? ORMQueryAscending
		: [part.sort isEqualToString:@"Descending"] ? ORMQueryDescending : ORMQueryUnsorted;
	NSMutableArray *steps = [NSMutableArray array];
	for (ORMQueryPart *stepPart in [part steps]) {
		ORMQueryStep *step = [self stepOf:stepPart parent:node model:model];
		if (step != nil) {
			[steps addObject:step];
		} else {
			self.isComplete = NO;
		}
	}
	node.steps = steps;
	NSMutableArray *values = [NSMutableArray array];
	for (ORMQueryPart *valuePart in [part values]) {
		ORMObjectType *valueType = [model elementWithId:valuePart.ref ?: @""];
		ORMQueryExpression *expression = valuePart.expression != nil
			? [ORMQueryExpression expressionWithCanonicalText:valuePart.expression reason:NULL] : nil;
		if (![valueType isKindOfClass:[ORMObjectType class]] || expression == nil || [valuePart.name length] == 0) {
			self.isComplete = NO;
			continue;
		}
		ORMQueryNode *value = [self nodeOf:valuePart type:valueType role:nil model:model];
		value.isValue = YES;
		value.name = valuePart.name;
		value.expression = expression;
		value.valueOf = node;
		[values addObject:value];
	}
	node.values = values;
	return node;
}

- (ORMQueryStep *)stepOf:(ORMQueryPart *)part parent:(ORMQueryNode *)parent model:(ORMModel *)model
{
	ORMFactType *fact = [model elementWithId:part.ref];
	ORMRole *entry = [model elementWithId:part.roleId];
	if (![fact isKindOfClass:[ORMFactType class]] || ![entry isKindOfClass:[ORMRole class]] || entry.factType != fact) {
		return nil;
	}
	ORMQueryStep *step = [[ORMQueryStep alloc] init];
	step.identifier = part.identifier;
	step.factType = fact;
	step.entryRole = entry;
	step.parent = parent;
	step.operatorKind = [part.operatorName isEqualToString:@"Not"] ? ORMQueryNot
		: [part.operatorName isEqualToString:@"Maybe"] ? ORMQueryMaybe : ORMQueryAnd;
	step.inForm = self.kind == ORMQueryForm;
	step.formPart = [part.part isEqualToString:@"Entered"] ? ORMFormPartEntered
		: [part.part isEqualToString:@"Shown"] ? ORMFormPartShown : ORMFormPartNone;
	step.countComparison = part.countComparison;
	step.aggregateValue = part.countValueText;
	step.countValue = (NSUInteger)[step.aggregateValue integerValue];
	NSUInteger aggregate = [ORMQueryAggregateNames() indexOfObject:part.aggregateName ?: @"Count"];
	step.aggregate = aggregate != NSNotFound ? (ORMQueryAggregate)aggregate : ORMQueryCount;
	step.aggregateNodeId = part.aggregateNodeId;
	step.groupNodeId = part.groupNodeId;
	NSUInteger comparedIndex = part.compareAggregate != nil
		? [ORMQueryAggregateNames() indexOfObject:part.compareAggregate] : NSNotFound;
	step.comparesAggregates = comparedIndex != NSNotFound;
	step.comparedAggregate = comparedIndex != NSNotFound ? (ORMQueryAggregate)comparedIndex : ORMQueryCount;
	step.comparedGroupNodeId = part.compareGroupNode;
	NSMutableArray *nodes = [NSMutableArray array];
	for (ORMQueryPart *nodePart in [part nodes]) {
		ORMRole *role = [model elementWithId:nodePart.roleId];
		if (![role isKindOfClass:[ORMRole class]] || role.factType != fact || role == entry || role.player == nil) {
			self.isComplete = NO;
			continue;
		}
		ORMQueryNode *node = [self nodeOf:nodePart type:role.player role:role model:model];
		node.step = step;
		[nodes addObject:node];
	}
	step.nodes = nodes;
	return step;
}

+ (NSString *)nameOfAggregate:(ORMQueryAggregate)aggregate
{
	return [@[ @"count", @"total", @"avg", @"max", @"min" ] objectAtIndex:(NSUInteger)aggregate];
}

+ (NSArray<ORMRole *> *)rolesFrom:(ORMObjectType *)type
{
	NSMutableArray *roles = [NSMutableArray array];
	NSMutableArray *pending = [NSMutableArray arrayWithObject:type];
	NSMutableSet *seen = [NSMutableSet set];
	while ([pending count] > 0) {
		ORMObjectType *at = [pending objectAtIndex:0];
		[pending removeObjectAtIndex:0];
		if ([seen containsObject:at.identifier]) {
			continue;
		}
		[seen addObject:at.identifier];
		for (ORMRole *role in at.playedRoles) {
			/* A link fact type is gone through as its objectified fact
			 * type's role: NORMA's paths do. */
			if ((role.factType.kind == ORMFactTypeImplied && ![role.factType isLinkFactType])
			    || role.player.isImplicitBooleanValue) {
				continue;
			}
			/* The reference scheme is how a condition names the instance
			 * ("Branch = 52"), not a step. */
			if (role.factType == at.referenceModeFactType) {
				continue;
			}
			/* A supertype's roles are its subtypes' too; its link to its
			 * other subtypes is not. */
			if (at != type && role.isSupertypeMetaRole) {
				continue;
			}
			[roles addObject:role];
		}
		[pending addObjectsFromArray:at.supertypes];
	}
	return roles;
}

#pragma mark Reading it

- (NSArray<ORMQueryNode *> *)nodes
{
	NSMutableArray *nodes = [NSMutableArray array];
	if (self.root != nil) {
		[self collect:self.root into:nodes];
	}
	return nodes;
}

- (void)collect:(ORMQueryNode *)node into:(NSMutableArray *)nodes
{
	[nodes addObject:node];
	for (ORMQueryStep *step in node.steps) {
		for (ORMQueryNode *child in step.nodes) {
			[self collect:child into:nodes];
		}
	}
	[nodes addObjectsFromArray:node.values];
}

- (ORMQueryNode *)firstOccurrenceOf:(ORMQueryNode *)node
{
	if (node.label == nil) {
		return node;
	}
	for (ORMQueryNode *other in [self nodes]) {
		if (other.objectType == node.objectType && [other.label isEqualToString:node.label]) {
			return other;
		}
	}
	return node;
}

- (NSArray<ORMQueryNode *> *)projectedNodes
{
	return [[self nodes] filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(ORMQueryNode *node,
	                                                                                        NSDictionary *bindings) {
		(void)bindings;
		return node.isProjected;
	}]];
}

+ (NSString *)readingOfStep:(ORMQueryStep *)step
{
	return [self readingFrom:step.entryRole nodeRoles:[step.nodes valueForKey:@"role"]];
}

+ (NSArray<ORMRole *> *)nodeRolesFrom:(ORMRole *)entry
{
	NSMutableArray *roles = [NSMutableArray array];
	for (ORMRole *role in entry.factType.roles) {
		if (role != entry && !role.player.isImplicitBooleanValue) {
			[roles addObject:role];
		}
	}
	return roles;
}

/* The reading's text in the fact type's roles' order, its places the
 * step's: the entry {0}, the nodes {1} on; read from the entry, without
 * it. */
static NSString *
ORMStepReading(NSString *text, NSArray<ORMRole *> *roles, ORMRole *entry, NSArray<ORMRole *> *nodeRoles, BOOL fromEntry)
{
	NSMutableArray *places = [NSMutableArray array];
	for (ORMRole *role in roles) {
		NSUInteger index = [nodeRoles indexOfObjectIdenticalTo:role];
		[places addObject:role == entry ? @"{0}"
		                  : index != NSNotFound ? [NSString stringWithFormat:@"{%lu}", (unsigned long)index + 1] : @""];
	}
	NSString *rewritten = ORMRewritePlaceholders(text, places);
	/* Read from the entry role: the node above is the subject. */
	if (fromEntry && [rewritten hasPrefix:@"{0}"]) {
		rewritten = [[rewritten substringFromIndex:3]
			stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
	}
	return rewritten;
}

+ (NSString *)readingFrom:(ORMRole *)entry nodeRoles:(NSArray<ORMRole *> *)nodeRoles
{
	/* A subtype fact type reads as the model reads it, from the entry. */
	NSArray *roles = [entry.factType subtypeReadingRolesFrom:entry];
	if (roles != nil) {
		return ORMStepReading(ORMSubtypeReadingText, roles, entry, nodeRoles, YES);
	}
	ORMReadingOrder *start = [entry.factType readingOrderStartingWithRole:entry];
	ORMReadingOrder *chosen = [(ORMReading *)[start.readings firstObject] readsFromFirstRole] ? start : nil;
	ORMReadingOrder *order = chosen ?: [entry.factType.readingOrders firstObject];
	NSString *text = [[order.readings firstObject] text];
	return text != nil ? ORMStepReading(text, order.roles, entry, nodeRoles, chosen != nil) : @"";
}

+ (NSArray<NSString *> *)readingsFrom:(ORMRole *)entry nodeRoles:(NSArray<ORMRole *> *)nodeRoles
{
	NSMutableOrderedSet *readings = [NSMutableOrderedSet orderedSetWithObject:[self readingFrom:entry nodeRoles:nodeRoles]];
	if ([entry.factType subtypeReadingRolesFrom:entry] == nil) {
		for (ORMReadingOrder *order in entry.factType.readingOrders) {
			BOOL fromEntry = [order.roles firstObject] == entry;
			for (ORMReading *reading in order.readings) {
				if (reading.text != nil) {
					[readings addObject:ORMStepReading(reading.text, order.roles, entry, nodeRoles,
					                                   fromEntry && [reading readsFromFirstRole])];
				}
			}
		}
	}
	[readings removeObject:@""];
	return [readings array];
}

- (NSString *)conditionText:(ORMQueryNode *)node
{
	if (node.comparison == nil) {
		return @"";
	}
	if (node.comparedNode != nil) {
		return [NSString stringWithFormat:@" %@ %@", node.comparison, [node.comparedNode designation]];
	}
	NSString *value = node.value ?: @"";
	if ([node.comparison isEqualToString:@"in"]) {
		return [NSString stringWithFormat:@" in (%@)", value];
	}
	if (![node isNumeric]) {
		/* Quoted, a quote in it doubled, as SQL does. */
		value = [NSString stringWithFormat:@"'%@'", [value stringByReplacingOccurrencesOfString:@"'" withString:@"''"]];
	}
	return [NSString stringWithFormat:@" %@ %@", node.comparison, value];
}

- (NSString *)nodeText:(ORMQueryNode *)node
{
	/* A value node with what it computes: "Length = Quantity2 - Quantity1";
	 * its type where it is not the first node's it uses ("Minutes:
	 * Minutes = minutes(Moment1, Moment2)"). */
	NSString *computed = @"";
	if (node.isValue) {
		ORMQueryNode *first = nil;
		NSString *firstId = node.expression.kind == ORMQueryExpressionAggregate && [node.expression.function isEqualToString:@"count"]
			? nil : [[node.expression nodeIds] firstObject];
		for (ORMQueryNode *each in [self nodes]) {
			first = [each.identifier isEqualToString:firstId ?: @""] ? each : first;
		}
		NSString *typed = [first.objectType valueType] == node.objectType ? @""
			: [NSString stringWithFormat:@": %@", node.objectType.name ?: @"?"];
		computed = [NSString stringWithFormat:@"%@ = %@", typed, [node.expression textWithDesignations:[self designationsById]]];
	}
	/* Its marks last, "(shown, descending)": a form's node entered or shown,
	 * another query's ticked one shown; its sort. "= ?" gives it. */
	NSMutableArray *marks = [NSMutableArray array];
	if (self.kind != ORMQueryForm ? node.isProjected : node.formPart == ORMFormPartShown) {
		[marks addObject:@"shown"];
	} else if (self.kind == ORMQueryForm && node.formPart == ORMFormPartEntered) {
		[marks addObject:@"entered"];
	}
	if (node.sortOrder != ORMQueryUnsorted) {
		[marks addObject:node.sortOrder == ORMQueryAscending ? @"ascending" : @"descending"];
	}
	NSString *marked = [marks count] > 0 ? [NSString stringWithFormat:@" (%@)", [marks componentsJoinedByString:@", "]] : @"";
	return [NSString stringWithFormat:@"%@%@%@%@%@", [node designation], computed, node.isGiven ? @" = ?" : @"",
	                                  [self conditionText:node], marked];
}

- (NSDictionary<NSString *, NSString *> *)designationsById
{
	NSMutableDictionary *designations = [NSMutableDictionary dictionary];
	for (ORMQueryNode *node in [self nodes]) {
		[designations setObject:[node designation] forKey:node.identifier ?: @""];
	}
	return designations;
}

- (NSDictionary<NSString *, NSString *> *)nodeIdsByDesignationAmong:(NSArray<ORMQueryNode *> *)nodes
{
	NSMutableDictionary *ids = [NSMutableDictionary dictionary];
	NSMutableSet *ambiguous = [NSMutableSet set];
	for (ORMQueryNode *node in nodes) {
		NSString *designation = [node designation];
		ORMQueryNode *first = [self firstOccurrenceOf:node];
		NSString *known = [ids objectForKey:designation];
		/* Two nodes of a designation are one object only by a label. */
		if (known != nil && ![known isEqualToString:first.identifier]) {
			[ambiguous addObject:designation];
		}
		if (known == nil) {
			[ids setObject:first.identifier forKey:designation];
		}
	}
	[ids removeObjectsForKeys:[ambiguous allObjects]];
	return ids;
}

+ (NSString *)nameOfCalculationFunction:(ORMQueryCalculationFunction)function
{
	NSArray *names = @[ @"value", @"count", @"total", @"avg", @"max", @"min" ];
	return (NSUInteger)function < [names count] ? [names objectAtIndex:(NSUInteger)function] : @"value";
}

- (NSString *)outlineText
{
	if (self.root == nil) {
		return @"";
	}
	NSMutableString *out = [NSMutableString string];
	if (self.kind == ORMQueryConstraint) {
		/* Its rows are what must not be. */
		[out appendString:self.isDeontic ? @"It is forbidden that:\n" : @"It is impossible that:\n"];
	} else if (self.kind == ORMQueryCalculation) {
		[out appendFormat:@"%@ of each %@ is %@(%@) of:\n", self.name, self.root.objectType.name ?: @"?",
		                  [ORMQuery nameOfCalculationFunction:self.calculationFunction],
		                  [self.calculatedNode designation] ?: @"?"];
	} else if (self.kind == ORMQueryDerivation && self.derivedFactType != nil) {
		[out appendFormat:@"Derivation of \"%@\":\n",
		                  [self.derivedFactType displayText]];
	} else if (self.kind == ORMQueryDerivation && self.derivedSubtype != nil) {
		/* A subtype by its name, unquoted: "Derivation of Cost:". */
		[out appendFormat:@"Derivation of %@:\n", self.derivedSubtype.name];
	} else if (self.kind == ORMQueryDerivation) {
		[out appendString:@"Derivation:\n"];
	} else if (self.kind == ORMQueryForm && [self.withFormNames count] > 0) {
		/* "Form Onboard, with NewSupplier and NewCarrier:". */
		NSArray *names = self.withFormNames;
		NSString *last = [names lastObject];
		NSString *listed = [names count] > 1 ? [NSString stringWithFormat:@"%@ and %@",
		                                                                 [[names subarrayWithRange:NSMakeRange(0, [names count] - 1)]
		                                                                     componentsJoinedByString:@", "], last]
		                                     : last;
		[out appendFormat:@"Form %@, with %@:\n", self.name, listed];
	} else if (self.kind == ORMQueryForm) {
		[out appendFormat:@"Form %@:\n", self.name];
	}
	[out appendFormat:@"%@\n", [self nodeText:self.root]];
	[self outlineSteps:self.root indent:1 into:out];
	return out;
}

- (ORMQuerySubschema *)subschemaInModel:(ORMModel *)model
{
	NSMutableSet *facts = [NSMutableSet set], *types = [NSMutableSet set];
	for (ORMQueryNode *node in [self nodes]) {
		if (!node.isValue && node.objectType != nil) {
			[types addObject:node.objectType];
		}
		for (ORMQueryStep *step in node.steps) {
			[facts addObject:step.factType];
		}
	}
	ORMQuerySubschema *subschema = [[ORMQuerySubschema alloc] init];
	NSMutableArray *factTypes = [NSMutableArray array], *objectTypes = [NSMutableArray array];
	for (ORMFactType *fact in model.factTypes) {
		if ([facts containsObject:fact]) {
			[factTypes addObject:fact];
		}
	}
	for (ORMObjectType *type in model.objectTypes) {
		if ([types containsObject:type]) {
			[objectTypes addObject:type];
		}
	}
	subschema.factTypes = factTypes;
	subschema.objectTypes = objectTypes;
	NSMutableArray *constraints = [NSMutableArray array];
	for (ORMConstraint *constraint in model.constraints) {
		NSArray *spanned = [constraint factTypes];
		if ([spanned count] > 0 && [[NSSet setWithArray:spanned] isSubsetOfSet:facts]) {
			[constraints addObject:constraint];
		}
	}
	subschema.constraints = constraints;
	return subschema;
}

- (void)outlineSteps:(ORMQueryNode *)node indent:(NSUInteger)indent into:(NSMutableString *)out
{
	NSString *pad = [@"" stringByPaddingToLength:indent * 2 withString:@" " startingAtIndex:0];
	BOOL first = YES;
	for (ORMQueryStep *step in node.steps) {
		NSMutableArray *places = [NSMutableArray arrayWithObject:[NSString stringWithFormat:@"that %@", node.objectType.name]];
		for (ORMQueryNode *each in step.nodes) {
			[places addObject:[self nodeText:each]];
		}
		NSString *reading = ORMRewritePlaceholders([ORMQuery readingOfStep:step], places);
		NSString *operator = step.operatorKind == ORMQueryNot ? @"not " : step.operatorKind == ORMQueryMaybe ? @"maybe "
		                                                                                                       : @"";
		/* A form's unary step: entered or shown, after its reading. */
		NSString *mark = step.formPart == ORMFormPartEntered ? @" (entered)"
			: step.formPart == ORMFormPartShown ? @" (shown)" : @"";
		[out appendFormat:@"%@+ %@%@%@%@\n", pad, node.combinesWithOr && !first ? @"or " : @"", operator, reading, mark];
		first = NO;
		if (step.countComparison != nil && step.aggregateNode != nil) {
			NSString *compared = step.comparesAggregates
				? [NSString stringWithFormat:@"%@(%@) for %@", [ORMQuery nameOfAggregate:step.comparedAggregate],
				                             [step.aggregateNode designation], [step.comparedGroupNode designation]]
				: step.aggregateValue ?: @"";
			[out appendFormat:@"%@  + %@(%@) for %@ %@ %@\n", pad, [ORMQuery nameOfAggregate:step.aggregate],
			                  [step.aggregateNode designation], [step.groupNode ?: node designation],
			                  step.countComparison, compared];
		}
		for (ORMQueryNode *child in step.nodes) {
			if ([child.steps count] == 0 && [child.values count] == 0) {
				continue;
			}
			if (child != [step.nodes firstObject]) {
				[out appendFormat:@"%@  %@:\n", pad, [child outlineNameUnder:step]];
			}
			[self outlineSteps:child indent:indent + 1 into:out];
		}
	}
	/* Its value nodes, after its steps, without a "+". */
	for (ORMQueryNode *value in node.values) {
		[out appendFormat:@"%@%@\n", pad, [self nodeText:value]];
	}
}

#pragma mark As logic

- (ORMRelation *)relation
{
	if (self.root == nil) {
		return nil;
	}
	/* A variable for each node, but one for each label of an object type:
	 * those nodes are the same object. */
	NSMutableDictionary *variables = [NSMutableDictionary dictionary];
	for (ORMQueryNode *node in [self nodes]) {
		ORMQueryNode *first = [self firstOccurrenceOf:node];
		ORMVariable *variable = [variables objectForKey:first.identifier] ?: [ORMVariable variableOf:node.objectType];
		if (node.isValue) {
			variable.name = node.name;
		}
		[variables setObject:variable forKey:node.identifier];
	}
	ORMFormula *formula = [self formulaOf:self.root variables:variables];
	/* A derivation's in the order of its fact type's roles. */
	NSArray *listed = (self.kind == ORMQueryDerivation ? [self derivedColumns] : nil) ?: [self projectedNodes];
	if (self.kind == ORMQueryDerivation && [self derivedColumns] == nil && [self derivedColumnGroups] != nil) {
		listed = [[self derivedColumnGroups] valueForKeyPath:@"@unionOfArrays.self"];
	}
	NSMutableArray *columns = [NSMutableArray array];
	for (ORMQueryNode *node in listed) {
		[columns addObject:[variables objectForKey:node.identifier]];
	}
	if ([columns count] == 0) {
		[columns addObject:[variables objectForKey:self.root.identifier]];
	}
	return [ORMRelation relationWithFormula:formula columns:columns variables:variables];
}

- (ORMFormula *)conditionOf:(ORMQueryNode *)node variables:(NSDictionary *)variables
{
	if (node.comparison == nil) {
		return nil;
	}
	if (node.comparedNode != nil) {
		return [ORMFormula compare:node.comparison
		                  operands:@[ [ORMTerm termWithVariable:[variables objectForKey:node.identifier]],
		                              [ORMTerm termWithVariable:[variables objectForKey:node.comparedNode.identifier]] ]];
	}
	/* A value as FORML writes one: text quoted, numbers not; one of a list
	 * as any of them. */
	NSMutableArray *alternatives = [NSMutableArray array];
	for (NSString *each in [node comparedValues]) {
		NSString *value = [node isNumeric] ? each : [NSString stringWithFormat:@"'%@'", each];
		[alternatives addObject:[ORMFormula compare:[node.comparison isEqualToString:@"in"] ? @"=" : node.comparison
		                                   operands:@[ [ORMTerm termWithVariable:[variables objectForKey:node.identifier]],
		                                               [ORMTerm termWithConstant:value] ]]];
	}
	return [alternatives count] == 1 ? [alternatives firstObject] : [ORMFormula combine:ORMFormulaOr children:alternatives];
}

- (ORMFormula *)formulaOf:(ORMQueryNode *)node variables:(NSDictionary *)variables
{
	NSMutableArray *conjuncts = [NSMutableArray array];
	ORMFormula *condition = [self conditionOf:node variables:variables];
	if (condition != nil) {
		[conjuncts addObject:condition];
	}
	NSMutableArray *steps = [NSMutableArray array];
	for (ORMQueryStep *step in node.steps) {
		[steps addObject:[self formulaOfStep:step variables:variables]];
	}
	if (node.combinesWithOr && [steps count] > 1) {
		[conjuncts addObject:[ORMFormula combine:ORMFormulaOr children:steps]];
	} else {
		[conjuncts addObjectsFromArray:steps];
	}
	/* Each value node is its expression's value: "Length = subtract(Quantity2,
	 * Quantity1)", then its own condition. */
	for (ORMQueryNode *value in node.values) {
		[conjuncts addObject:[ORMFormula compare:@"="
		                                operands:@[ [ORMTerm termWithVariable:[variables objectForKey:value.identifier]],
		                                            [value.expression termWith:variables] ]]];
		ORMFormula *valueCondition = [self conditionOf:value variables:variables];
		if (valueCondition != nil) {
			[conjuncts addObject:valueCondition];
		}
	}
	return [conjuncts count] == 1 ? [conjuncts firstObject] : [ORMFormula combine:ORMFormulaAnd children:conjuncts];
}

- (ORMFormula *)formulaOfStep:(ORMQueryStep *)step variables:(NSDictionary *)variables
{
	NSMutableDictionary *terms = [NSMutableDictionary dictionary];
	[terms setObject:[ORMTerm termWithVariable:[variables objectForKey:step.parent.identifier]]
	          forKey:step.entryRole.identifier];
	for (ORMQueryNode *node in step.nodes) {
		[terms setObject:[ORMTerm termWithVariable:[variables objectForKey:node.identifier]] forKey:node.role.identifier];
	}
	ORMFormula *atom = step.readOperator == ORMQueryMaybe ? [ORMFormula optionalFact:step.factType terms:terms]
	                                                      : [ORMFormula fact:step.factType terms:terms];
	NSMutableArray *conjuncts = [NSMutableArray arrayWithObject:atom];
	for (ORMQueryNode *node in step.nodes) {
		ORMFormula *inner = [self formulaOf:node variables:variables];
		if (inner != nil && !(inner.kind == ORMFormulaAnd && [inner.children count] == 0)) {
			[conjuncts addObject:inner];
		}
	}
	if (step.countComparison != nil && step.aggregateNode != nil) {
		NSArray *functions = @[ @"count", @"total", @"average", @"maximum", @"minimum" ];
		ORMTerm *argument = [ORMTerm termWithVariable:[variables objectForKey:step.aggregateNode.identifier]];
		/* "for that Employee" only where it is for another than the node
		 * above, or compared with another aggregate. */
		BOOL grouped = step.groupNode != step.parent || step.comparesAggregates;
		ORMTerm *aggregate = [ORMTerm termWithFunction:[functions objectAtIndex:(NSUInteger)step.aggregate]
		                                     arguments:@[ argument ] aggregate:YES
		                                         group:grouped ? [ORMTerm termWithVariable:[variables objectForKey:
		                                                                                     step.groupNode.identifier]]
		                                                       : nil];
		ORMTerm *other = step.comparesAggregates
			? [ORMTerm termWithFunction:[functions objectAtIndex:(NSUInteger)step.comparedAggregate] arguments:@[ argument ]
			                  aggregate:YES
			                      group:[ORMTerm termWithVariable:[variables objectForKey:step.comparedGroupNode.identifier]]]
			: [ORMTerm termWithConstant:step.aggregateValue ?: @""];
		[conjuncts addObject:[ORMFormula compare:step.countComparison operands:@[ aggregate, other ]]];
	}
	ORMFormula *formula = [conjuncts count] == 1 ? atom : [ORMFormula combine:ORMFormulaAnd children:conjuncts];
	return step.readOperator == ORMQueryNot ? [ORMFormula not:formula] : formula;
}

@end

#pragma mark Editing

@implementation ORMQueryEditor

@synthesize editor = _editor;

- (instancetype)initWithEditor:(ORMEditor *)editor
{
	if ((self = [super init])) {
		_editor = editor;
	}
	return self;
}

- (NSString *)addQueryNamed:(NSString *)name from:(NSString *)objectTypeId reason:(NSString **)reason
{
	ORMObjectType *type = [_editor.model elementWithId:objectTypeId];
	if (![type isKindOfClass:[ORMObjectType class]]) {
		if (reason != NULL) {
			*reason = @"A query starts at an object type.";
		}
		return nil;
	}
	ORMStoredQuery *query = [[ORMStoredQuery alloc] initWithModel:_editor.model];
	query.name = [name length] > 0 ? name : [NSString stringWithFormat:@"%@ Query", type.name];
	ORMQueryPart *root = [[ORMQueryPart alloc] init];
	root.identifier = ORMNewId();
	root.ref = type.identifier;
	root.projected = @"true";
	query.root = root;
	[_editor modelChange:@"Add Query" with:^{
		[self->_editor willChange:query];
		[self->_editor.model addElement:query];
		[self->_editor wrote:query];
	}];
	return query.identifier;
}

/* The fact type a derivation is of. */
- (ORMFactType *)derivedFactTypeOf:(ORMStoredQuery *)query
{
	ORMFactType *derived = [query.kind isEqualToString:@"Derivation"] ? [_editor.model elementWithId:query.of] : nil;
	return [derived isKindOfClass:[ORMFactType class]] ? derived : nil;
}

- (void)removeQuery:(NSString *)queryId
{
	ORMStoredQuery *query = [_editor.model storedQueryWithId:queryId];
	if (query == nil) {
		return;
	}
	ORMFactType *derived = [self derivedFactTypeOf:query];
	[_editor modelChange:@"Remove Query" with:^{
		[self->_editor.model removeElement:query];
		[self->_editor deleted:query];
		/* What it derived is asserted again. */
		[self->_editor.factTypeEditor removeQueryRuleOf:derived];
	}];
}

- (BOOL)renameQuery:(NSString *)queryId to:(NSString *)name reason:(NSString **)reason
{
	ORMStoredQuery *query = [_editor.model storedQueryWithId:queryId];
	if (query == nil || [name length] == 0) {
		if (reason != NULL) {
			*reason = query == nil ? @"There is no such query." : @"A query needs a name.";
		}
		return NO;
	}
	if (![query.name isEqualToString:name]) {
		[_editor modelChange:@"Rename Query" with:^{
			[self->_editor willChange:query];
			query.name = name;
			[self->_editor wrote:query];
		}];
	}
	return YES;
}

- (BOOL)setWithForms:(NSArray<NSString *> *)formIds ofQuery:(NSString *)queryId reason:(NSString **)reason
{
	ORMStoredQuery *query = [_editor.model storedQueryWithId:queryId];
	NSString *why = query == nil ? @"There is no such query."
	              : ![query.kind isEqualToString:@"Form"] ? @"Only a form is made or changed with others." : nil;
	for (NSString *formId in formIds) {
		ORMStoredQuery *other = [_editor.model storedQueryWithId:formId];
		if (why == nil && ([formId isEqualToString:queryId] || ![other.kind isEqualToString:@"Form"])) {
			why = @"A form is made or changed with other forms of the model's.";
		} else if (why == nil && [other.with length] > 0) {
			why = [NSString stringWithFormat:@"%@ has anchors of its own: a form is made with forms of one anchor each.", other.name];
		} else if (why == nil && [[formIds indexesOfObjectsPassingTest:^BOOL(NSString *each, NSUInteger i, BOOL *stop) {
			           return [each isEqualToString:formId];
		           }] count] > 1) {
			why = @"A form is made with each other form once.";
		}
	}
	if (why != nil) {
		if (reason != NULL) {
			*reason = why;
		}
		return NO;
	}
	NSString *with = [formIds count] > 0 ? [formIds componentsJoinedByString:@" "] : nil;
	if ([query.with ?: @"" isEqualToString:with ?: @""]) {
		return YES;
	}
	[_editor modelChange:@"Set Forms Made With" with:^{
		[self->_editor willChange:query];
		query.with = with;
		[self->_editor wrote:query];
	}];
	return YES;
}

- (BOOL)setKind:(ORMQueryKind)kind ofQuery:(NSString *)queryId reason:(NSString **)reason
{
	ORMStoredQuery *query = [_editor.model storedQueryWithId:queryId];
	if (query == nil || (NSUInteger)kind >= [ORMQueryKindNames() count]) {
		if (reason != NULL) {
			*reason = query == nil ? @"There is no such query."
			                       : @"A query lists, is a constraint, a calculation, a derivation or a form.";
		}
		return NO;
	}
	NSString *name = kind == ORMQueryList ? nil : [ORMQueryKindNames() objectAtIndex:(NSUInteger)kind];
	if ([query.kind ?: @"List" isEqualToString:name ?: @"List"]) {
		return YES;
	}
	NSArray *titles = @[ @"Make Query a List", @"Make Query a Constraint", @"Make Query a Calculation",
		              @"Make Query a Derivation", @"Make Query a Form" ];
	BOOL wasForm = [query.kind isEqualToString:@"Form"];
	ORMFactType *derived = [self derivedFactTypeOf:query];
	[_editor modelChange:[titles objectAtIndex:(NSUInteger)kind] with:^{
		[self->_editor willChange:query];
		query.kind = name;
		/* What only the kind it was had: a calculation's node and a
		 * derivation's fact type are both Of. */
		if (kind != ORMQueryConstraint) {
			query.modality = nil;
		}
		query.function = nil;
		query.of = nil;
		/* A form shows what was listed; what a form entered or showed is
		 * listed once it is not one, and nothing is given. */
		for (ORMQueryPart *part in kind == ORMQueryForm || wasForm ? [query.root tree] : @[]) {
			if (part.isStep) {
				/* A unary step is entered or shown only in a form. */
				part.part = kind == ORMQueryForm ? part.part : nil;
				continue;
			}
			if (kind == ORMQueryForm) {
				part.part = ORMBoolValue(part.projected, NO) ? @"Shown" : nil;
				part.projected = nil;
			} else {
				part.projected = part.part != nil ? @"true" : nil;
				part.part = nil;
				part.given = nil;
			}
		}
		[self->_editor wrote:query];
		/* No longer a derivation: the fact type is asserted again. */
		[self->_editor.factTypeEditor removeQueryRuleOf:derived];
	}];
	return YES;
}

- (BOOL)setDerivedFactType:(NSString *)factTypeId ofQuery:(NSString *)queryId reason:(NSString **)reason
{
	ORMStoredQuery *query = [_editor.model storedQueryWithId:queryId];
	ORMFactType *fact = [_editor.model elementWithId:factTypeId];
	ORMQuery *other = [fact isKindOfClass:[ORMFactType class]] ? [ORMQuery derivationOf:fact inModel:_editor.model] : nil;
	NSString *why = nil;
	if (query == nil) {
		why = @"There is no such query.";
	} else if (![query.kind isEqualToString:@"Derivation"]) {
		why = @"Only a derivation derives a fact type.";
	} else if (![fact isKindOfClass:[ORMFactType class]] || fact.kind != ORMFactTypeOrdinary) {
		why = @"A derivation derives a fact type.";
	} else if (other != nil && ![other.identifier isEqualToString:queryId]) {
		why = [NSString stringWithFormat:@"%@ derives it already.", other.name];
	} else if ([_editor.model.derivationRules objectForKey:fact.identifier].hasRolePath
	           || [_editor.model.derivationRules objectForKey:fact.identifier].hasExpression) {
		why = @"It has NORMA's own derivation rule.";
	}
	/* A note of its own gives way to the query's words; whether it is
	 * partly derived and stored stays. */
	if (why != nil) {
		if (reason != NULL) {
			*reason = why;
		}
		return NO;
	}
	if ([query.of isEqualToString:factTypeId]) {
		return YES;
	}
	ORMFactType *was = [self derivedFactTypeOf:query];
	NSString *name = query.name ?: @"";
	[_editor modelChange:@"Set Derived Fact Type" with:^{
		[self->_editor willChange:query];
		[self->_editor.factTypeEditor removeQueryRuleOf:was];
		query.of = factTypeId;
		[self->_editor wrote:query];
		[self->_editor.factTypeEditor setQueryRuleOf:fact words:name];
	}];
	return YES;
}

- (BOOL)setDerivedSubtype:(NSString *)objectTypeId ofQuery:(NSString *)queryId reason:(NSString **)reason
{
	ORMStoredQuery *query = [_editor.model storedQueryWithId:queryId];
	ORMObjectType *subtype = [_editor.model elementWithId:objectTypeId];
	ORMObjectType *root = query != nil ? [_editor.model elementWithId:query.root.ref] : nil;
	ORMQuery *other = [subtype isKindOfClass:[ORMObjectType class]]
		? [ORMQuery derivationOfSubtype:subtype inModel:_editor.model] : nil;
	ORMDerivationRule *rule = [_editor.model.derivationRules objectForKey:objectTypeId];
	NSString *why = nil;
	if (query == nil) {
		why = @"There is no such query.";
	} else if (![query.kind isEqualToString:@"Derivation"]) {
		why = @"Only a derivation derives a subtype.";
	} else if (![subtype isKindOfClass:[ORMObjectType class]] || ![root isKindOfClass:[ORMObjectType class]]
	           || ![subtype isSubtypeOf:root]) {
		why = @"A derivation of a subtype reads one of its supertypes.";
	} else if (other != nil && ![other.identifier isEqualToString:queryId]) {
		why = [NSString stringWithFormat:@"%@ derives it already.", other.name];
	} else if (rule.hasRolePath || rule.hasExpression) {
		why = @"It has NORMA's own derivation rule.";
	}
	if (why != nil) {
		if (reason != NULL) {
			*reason = why;
		}
		return NO;
	}
	if ([query.of isEqualToString:objectTypeId]) {
		return YES;
	}
	NSString *name = query.name ?: @"";
	[_editor modelChange:@"Set Derived Subtype" with:^{
		[self->_editor willChange:query];
		query.of = objectTypeId;
		[self->_editor wrote:query];
		/* NORMA's rule, in the modeller's words where it has them. */
		if (rule == nil) {
			[self->_editor.objectTypeEditor setDerivationNote:name ofSubtype:objectTypeId reason:NULL];
		}
	}];
	return YES;
}

- (BOOL)setDeontic:(BOOL)deontic ofQuery:(NSString *)queryId reason:(NSString **)reason
{
	ORMStoredQuery *query = [_editor.model storedQueryWithId:queryId];
	if (query == nil || ![query.kind isEqualToString:@"Constraint"]) {
		if (reason != NULL) {
			*reason = query == nil ? @"There is no such query." : @"Only a constraint is alethic or deontic.";
		}
		return NO;
	}
	if ([query.modality isEqualToString:@"Deontic"] != deontic) {
		[_editor modelChange:deontic ? @"Make Constraint Deontic" : @"Make Constraint Alethic" with:^{
			[self->_editor willChange:query];
			query.modality = deontic ? @"Deontic" : nil;
			[self->_editor wrote:query];
		}];
	}
	return YES;
}

- (BOOL)setCalculation:(ORMQueryCalculationFunction)function
                ofNode:(NSString *)nodeId
               inQuery:(NSString *)queryId
                reason:(NSString **)reason
{
	ORMStoredQuery *query = [_editor.model storedQueryWithId:queryId];
	ORMQueryPart *node = [query partWithId:nodeId step:NO];
	BOOL below = node != nil && node != query.root;
	if (query == nil || ![query.kind isEqualToString:@"Calculation"] || !below
	    || (NSUInteger)function >= [ORMCalculationFunctionNames() count]) {
		if (reason != NULL) {
			*reason = query == nil ? @"There is no such query."
				: (![query.kind isEqualToString:@"Calculation"]
				       ? @"Only a calculation computes a value."
				       : (!below ? @"A calculation is of a node below its object type." : @"There is no such function."));
		}
		return NO;
	}
	NSString *name = [ORMCalculationFunctionNames() objectAtIndex:(NSUInteger)function];
	if ([query.function isEqualToString:name] && [query.of isEqualToString:nodeId]) {
		return YES;
	}
	[_editor modelChange:@"Set Calculation" with:^{
		[self->_editor willChange:query];
		query.function = name;
		query.of = nodeId;
		[self->_editor wrote:query];
	}];
	return YES;
}

/* The object type of a node: its own, or its role's player. */
- (ORMObjectType *)typeOfQueryNode:(ORMQueryPart *)node
{
	if (node.roleId != nil) {
		ORMRole *role = [_editor.model elementWithId:node.roleId];
		return [role isKindOfClass:[ORMRole class]] ? role.player : nil;
	}
	ORMObjectType *type = [_editor.model elementWithId:node.ref];
	return [type isKindOfClass:[ORMObjectType class]] ? type : nil;
}

- (NSString *)addStepTo:(NSString *)nodeId through:(NSString *)roleId reason:(NSString **)reason
{
	ORMQueryPart *node = [_editor.model storedQueryPartWithId:nodeId step:NO];
	ORMObjectType *type = [self typeOfQueryNode:node];
	ORMRole *entry = [_editor.model elementWithId:roleId];
	if (node == nil || node.isValue || type == nil || ![entry isKindOfClass:[ORMRole class]]) {
		if (reason != NULL) {
			*reason = node.isValue ? @"A value node is computed: no step goes from it."
			                       : @"A step goes from a node of a query through a role.";
		}
		return nil;
	}
	if (![[ORMQuery rolesFrom:type] containsObject:entry]) {
		if (reason != NULL) {
			*reason = [NSString stringWithFormat:@"%@ does not play that role.", type.name];
		}
		return nil;
	}
	ORMQueryPart *step = [[ORMQueryPart alloc] init];
	step.isStep = YES;
	step.identifier = ORMNewId();
	step.ref = entry.factType.identifier;
	step.roleId = entry.identifier;
	for (ORMRole *role in entry.factType.roles) {
		if (role != entry && !role.player.isImplicitBooleanValue) {
			ORMQueryPart *child = [[ORMQueryPart alloc] init];
			child.identifier = ORMNewId();
			child.roleId = role.identifier;
			[step addPart:child];
		}
	}
	ORMStoredQuery *query = [_editor.model storedQueryOfPart:node];
	[_editor modelChange:@"Add Query Step" with:^{
		[self->_editor willChange:query];
		[node addPart:step];
		[self->_editor wrote:query];
	}];
	return step.identifier;
}

- (void)removeStep:(NSString *)stepId
{
	ORMQueryPart *step = [_editor.model storedQueryPartWithId:stepId step:YES];
	if (step == nil) {
		return;
	}
	/* A calculation of a node the step takes away is of none. */
	ORMStoredQuery *query = [_editor.model storedQueryOfPart:step];
	BOOL takesOf = NO;
	for (ORMQueryPart *node in query.of != nil ? [step tree] : @[]) {
		takesOf = takesOf || (!node.isStep && [node.identifier isEqualToString:query.of]);
	}
	NSArray *using = [self valuesIn:query using:[step tree]];
	[_editor modelChange:@"Remove Query Step" with:^{
		[self->_editor willChange:query];
		[step detach];
		for (ORMQueryPart *value in using) {
			[value detach];
		}
		if (takesOf) {
			query.of = nil;
		}
		[self->_editor wrote:query];
	}];
}

/* The query's value nodes that use one of the parts, or a value node that
 * does, outside them. */
- (NSArray<ORMQueryPart *> *)valuesIn:(ORMStoredQuery *)query using:(NSArray<ORMQueryPart *> *)parts
{
	NSMutableSet *gone = [NSMutableSet set];
	for (ORMQueryPart *part in parts) {
		[gone addObject:part.identifier ?: @""];
	}
	NSMutableArray *using = [NSMutableArray array];
	for (BOOL more = YES; more;) {
		more = NO;
		for (ORMQueryPart *part in [query.root tree]) {
			if (!part.isValue || [gone containsObject:part.identifier ?: @""]) {
				continue;
			}
			ORMQueryExpression *expression = [ORMQueryExpression expressionWithCanonicalText:part.expression reason:NULL];
			for (NSString *used in [expression nodeIds]) {
				if ([gone containsObject:used] && ![using containsObject:part]) {
					[using addObject:part];
					[gone addObject:part.identifier ?: @""];
					more = YES;
				}
			}
		}
	}
	return using;
}

/* A change to a part of a query. */
- (void)change:(NSString *)name part:(ORMQueryPart *)part with:(void (^)(void))change
{
	ORMStoredQuery *query = [_editor.model storedQueryOfPart:part];
	[_editor modelChange:name with:^{
		[self->_editor willChange:query];
		change();
		[self->_editor wrote:query];
	}];
}

- (void)setProjected:(BOOL)projected ofNode:(NSString *)nodeId
{
	ORMQueryPart *node = [_editor.model storedQueryPartWithId:nodeId step:NO];
	if (node == nil || ORMBoolValue(node.projected, NO) == projected) {
		return;
	}
	[self change:projected ? @"List in Query" : @"Do Not List in Query" part:node with:^{
		node.projected = projected ? @"true" : nil;
	}];
}

/* A node of a form, or nil, and why. */
- (ORMQueryPart *)formNode:(NSString *)nodeId reason:(NSString **)reason
{
	ORMQueryPart *node = [_editor.model storedQueryPartWithId:nodeId step:NO];
	if (node == nil || ![[_editor.model storedQueryOfPart:node].kind isEqualToString:@"Form"]) {
		if (reason != NULL) {
			*reason = node == nil ? @"There is no such node." : @"Only a form's nodes are entered, shown or given.";
		}
		return nil;
	}
	return node;
}

- (BOOL)setFormPart:(ORMQueryFormPart)formPart ofNode:(NSString *)nodeId reason:(NSString **)reason
{
	ORMQueryPart *node = [self formNode:nodeId reason:reason];
	if (node == nil) {
		return NO;
	}
	NSString *name = formPart == ORMFormPartEntered ? @"Entered" : formPart == ORMFormPartShown ? @"Shown" : nil;
	if (![node.part ?: @"" isEqualToString:name ?: @""]) {
		NSString *title = formPart == ORMFormPartEntered ? @"Enter in Form"
			: formPart == ORMFormPartShown ? @"Show in Form" : @"Neither Enter nor Show in Form";
		[self change:title part:node with:^{
			node.part = name;
		}];
	}
	return YES;
}

- (BOOL)setFormPart:(ORMQueryFormPart)formPart ofStep:(NSString *)stepId reason:(NSString **)reason
{
	ORMQueryPart *step = [_editor.model storedQueryPartWithId:stepId step:YES];
	ORMFactType *fact = [_editor.model elementWithId:step.ref ?: @""];
	if (step == nil || ![[_editor.model storedQueryOfPart:step].kind isEqualToString:@"Form"] || ![fact isKindOfClass:[ORMFactType class]]
	    || ![fact isUnary]) {
		if (reason != NULL) {
			*reason = step == nil ? @"There is no such step."
				: ![[_editor.model storedQueryOfPart:step].kind isEqualToString:@"Form"] ? @"Only a form's steps are entered or shown."
				: @"Only a unary step is entered or shown itself: mark its nodes.";
		}
		return NO;
	}
	NSString *name = formPart == ORMFormPartEntered ? @"Entered" : formPart == ORMFormPartShown ? @"Shown" : nil;
	if (![step.part ?: @"" isEqualToString:name ?: @""]) {
		NSString *title = formPart == ORMFormPartEntered ? @"Enter in Form"
			: formPart == ORMFormPartShown ? @"Show in Form" : @"Neither Enter nor Show in Form";
		[self change:title part:step with:^{
			step.part = name;
		}];
	}
	return YES;
}

- (BOOL)setGiven:(BOOL)given ofNode:(NSString *)nodeId reason:(NSString **)reason
{
	ORMQueryPart *node = [self formNode:nodeId reason:reason];
	if (node == nil) {
		return NO;
	}
	if (ORMBoolValue(node.given, NO) != given) {
		[self change:given ? @"Give to Form" : @"Do Not Give to Form" part:node with:^{
			node.given = given ? @"true" : nil;
		}];
	}
	return YES;
}

- (BOOL)setCondition:(NSString *)comparison value:(NSString *)value ofNode:(NSString *)nodeId reason:(NSString **)reason
{
	ORMQueryPart *node = [_editor.model storedQueryPartWithId:nodeId step:NO];
	if (node == nil) {
		if (reason != NULL) {
			*reason = @"There is no such node.";
		}
		return NO;
	}
	if (comparison != nil && ![ORMQueryComparisons() containsObject:comparison]) {
		if (reason != NULL) {
			*reason = [NSString stringWithFormat:@"A condition compares with %@.",
			                                     [ORMQueryComparisons() componentsJoinedByString:@", "]];
		}
		return NO;
	}
	if ([comparison isEqualToString:@"in"] && ORMQueryListValues(value ?: @"") == nil) {
		if (reason != NULL) {
			*reason = @"\"in\" takes a list of values: 'Maintenance', 'Repair'.";
		}
		return NO;
	}
	[self change:@"Set Query Condition" part:node with:^{
		node.comparison = comparison;
		node.value = comparison != nil ? (value ?: @"") : nil;
		node.compareTo = nil;
	}];
	return YES;
}

- (BOOL)setCondition:(NSString *)comparison
              toNode:(NSString *)otherNodeId
              ofNode:(NSString *)nodeId
              reason:(NSString **)reason
{
	ORMQueryPart *node = [_editor.model storedQueryPartWithId:nodeId step:NO];
	ORMQueryPart *other = [_editor.model storedQueryPartWithId:otherNodeId step:NO];
	if (node == nil || other == nil || node == other || [_editor.model storedQueryOfPart:node] != [_editor.model storedQueryOfPart:other]) {
		if (reason != NULL) {
			*reason = @"A condition compares a node with another of the same query.";
		}
		return NO;
	}
	if (![ORMQueryComparisons() containsObject:comparison ?: @""] || [comparison isEqualToString:@"in"]) {
		if (reason != NULL) {
			*reason = [NSString stringWithFormat:@"A condition compares with %@.",
			                                     [ORMQueryComparisons() componentsJoinedByString:@", "]];
		}
		return NO;
	}
	ORMObjectType *type = [self typeOfQueryNode:node];
	ORMObjectType *otherType = [self typeOfQueryNode:other];
	if (type == nil || type != otherType) {
		if (reason != NULL) {
			*reason = [NSString stringWithFormat:@"%@ is compared with another %@.", type.name, type.name];
		}
		return NO;
	}
	[self change:@"Set Query Condition" part:node with:^{
		node.comparison = comparison;
		node.value = nil;
		node.compareTo = otherNodeId;
	}];
	return YES;
}

- (void)setLabel:(NSString *)label ofNode:(NSString *)nodeId
{
	ORMQueryPart *node = [_editor.model storedQueryPartWithId:nodeId step:NO];
	NSString *value = [label length] > 0 ? label : nil;
	if (node == nil || [node.label ?: @"" isEqualToString:value ?: @""]) {
		return;
	}
	[self change:@"Set Query Label" part:node with:^{
		node.label = value;
	}];
}

- (void)setCombinesWithOr:(BOOL)flag ofNode:(NSString *)nodeId
{
	ORMQueryPart *node = [_editor.model storedQueryPartWithId:nodeId step:NO];
	if (node == nil || [node.combine isEqualToString:@"Or"] == flag) {
		return;
	}
	[self change:@"Set Query Alternatives" part:node with:^{
		node.combine = flag ? @"Or" : nil;
	}];
}

- (void)setOperator:(ORMQueryOperator)operatorKind ofStep:(NSString *)stepId
{
	ORMQueryPart *step = [_editor.model storedQueryPartWithId:stepId step:YES];
	NSString *value = operatorKind == ORMQueryNot ? @"Not" : operatorKind == ORMQueryMaybe ? @"Maybe" : nil;
	if (step == nil || [step.operatorName ?: @"" isEqualToString:value ?: @""]) {
		return;
	}
	[self change:@"Set Query Operator" part:step with:^{
		step.operatorName = value;
	}];
}

- (BOOL)setCount:(NSString *)comparison
           value:(NSUInteger)value
          ofStep:(NSString *)stepId
          reason:(NSString **)reason
{
	ORMQueryPart *step = [_editor.model storedQueryPartWithId:stepId step:YES];
	if (step == nil || (comparison != nil && ![ORMQueryComparisons() containsObject:comparison])) {
		if (reason != NULL) {
			*reason = step == nil ? @"There is no such step."
			                      : [NSString stringWithFormat:@"A count compares with %@.",
			                                                   [ORMQueryComparisons() componentsJoinedByString:@", "]];
		}
		return NO;
	}
	[self change:@"Set Query Count" part:step with:^{
		step.countComparison = comparison;
		step.countValueText = comparison != nil ? [NSString stringWithFormat:@"%lu", (unsigned long)value] : nil;
		step.aggregateName = nil;
		step.aggregateNodeId = nil;
		if (comparison == nil) {
			step.groupNodeId = nil;
			step.compareAggregate = nil;
			step.compareGroupNode = nil;
		}
	}];
	return YES;
}

- (BOOL)setAggregate:(ORMQueryAggregate)aggregate
              ofNode:(NSString *)nodeId
          comparison:(NSString *)comparison
               value:(NSString *)value
              ofStep:(NSString *)stepId
              reason:(NSString **)reason
{
	ORMQueryPart *step = [_editor.model storedQueryPartWithId:stepId step:YES];
	ORMQueryPart *node = nodeId != nil ? [_editor.model storedQueryPartWithId:nodeId step:NO] : nil;
	/* The node is one of the step's or below them. */
	BOOL below = node == nil;
	for (ORMQueryPart *at = [node parent]; at != nil && !below; at = [at parent]) {
		below = at == step;
	}
	if (step == nil || !below || (comparison != nil && ![ORMQueryComparisons() containsObject:comparison])) {
		if (reason != NULL) {
			*reason = step == nil ? @"There is no such step."
				: !below ? @"An aggregate is of a node the step reaches."
				         : [NSString stringWithFormat:@"An aggregate compares with %@.",
				                                      [ORMQueryComparisons() componentsJoinedByString:@", "]];
		}
		return NO;
	}
	ORMObjectType *type = node != nil ? [self typeOfQueryNode:node] : nil;
	ORMObjectType *valued = [type valueType];
	if ((aggregate == ORMQueryTotal || aggregate == ORMQueryAverage) && type != nil
	    && ![valued.dataType isNumeric]) {
		if (reason != NULL) {
			*reason = [NSString stringWithFormat:@"A total or an average is of numbers; %@ is not one.", type.name];
		}
		return NO;
	}
	[self change:@"Set Query Aggregate" part:step with:^{
		step.countComparison = comparison;
		step.countValueText = comparison != nil ? (value ?: @"") : nil;
		step.aggregateName = comparison != nil && aggregate != ORMQueryCount
			? [ORMQueryAggregateNames() objectAtIndex:(NSUInteger)aggregate] : nil;
		step.aggregateNodeId = comparison != nil ? nodeId : nil;
	}];
	return YES;
}

- (BOOL)setGroupNode:(NSString *)nodeId ofStep:(NSString *)stepId reason:(NSString **)reason
{
	ORMQueryPart *step = [_editor.model storedQueryPartWithId:stepId step:YES];
	ORMQueryPart *node = nodeId != nil ? [_editor.model storedQueryPartWithId:nodeId step:NO] : nil;
	if (step == nil || (nodeId != nil && (node == nil || ![node isAbove:step]))) {
		if (reason != NULL) {
			*reason = step == nil ? @"There is no such step." : @"An aggregate is for a node above its step.";
		}
		return NO;
	}
	/* The parent is the default: said by nothing. */
	NSString *value = node != nil && node != [step parent] ? nodeId : nil;
	if ([step.groupNodeId ?: @"" isEqualToString:value ?: @""]) {
		return YES;
	}
	[self change:@"Set Query Aggregate Group" part:step with:^{
		step.groupNodeId = value;
	}];
	return YES;
}

- (BOOL)setComparedAggregate:(ORMQueryAggregate)aggregate
                       group:(NSString *)nodeId
                      ofStep:(NSString *)stepId
                      reason:(NSString **)reason
{
	ORMQueryPart *step = [_editor.model storedQueryPartWithId:stepId step:YES];
	ORMQueryPart *node = nodeId != nil ? [_editor.model storedQueryPartWithId:nodeId step:NO] : nil;
	if (step == nil || step.countComparison == nil || (nodeId != nil && (node == nil || ![node isAbove:step]))) {
		if (reason != NULL) {
			*reason = step == nil ? @"There is no such step."
				: step.countComparison == nil ? @"The step has no aggregate to compare."
				                    : @"The aggregate compared with is for a node above the step.";
		}
		return NO;
	}
	[self change:@"Set Query Compared Aggregate" part:step with:^{
		step.compareAggregate = nodeId != nil ? [ORMQueryAggregateNames() objectAtIndex:(NSUInteger)aggregate] : nil;
		step.compareGroupNode = nodeId;
	}];
	return YES;
}

- (void)setSortOrder:(ORMQuerySort)order ofNode:(NSString *)nodeId
{
	ORMQueryPart *node = [_editor.model storedQueryPartWithId:nodeId step:NO];
	NSString *value = order == ORMQueryAscending ? @"Ascending" : order == ORMQueryDescending ? @"Descending" : nil;
	if (node == nil || [node.sort ?: @"" isEqualToString:value ?: @""]) {
		return;
	}
	[self change:@"Set Query Sort" part:node with:^{
		node.sort = value;
	}];
}

#pragma mark Value nodes

/* Whether the name is one a value node can have: a word, as an expression
 * names a node. */
static BOOL
ORMIsValueName(NSString *name)
{
	ORMQueryExpression *read = [ORMQueryExpression expressionWithText:name designations:@{ name ?: @"": @"_" } reason:NULL];
	return [name length] > 0 && read.kind == ORMQueryExpressionNode;
}

- (ORMQueryExpression *)expression:(NSString *)text
                           inQuery:(ORMQuery *)view
                             under:(ORMQueryNode *)under
                            before:(NSUInteger)end
                              type:(ORMObjectType **)type
                            reason:(NSString **)reason
{
	NSArray *nodes = [view nodes];
	NSArray *before = [nodes subarrayWithRange:NSMakeRange(0, MIN(end, [nodes count]))];
	NSString *why = nil;
	ORMQueryExpression *expression = [ORMQueryExpression expressionWithText:text
	                                                           designations:[view nodeIdsByDesignationAmong:before]
	                                                                 reason:&why];
	NSMutableSet *numeric = [NSMutableSet set];
	NSMutableSet *temporal = [NSMutableSet set];
	NSMutableDictionary *byId = [NSMutableDictionary dictionary];
	for (ORMQueryNode *node in before) {
		[byId setObject:node forKey:node.identifier ?: @""];
		if ([node isNumeric]) {
			[numeric addObject:node.identifier ?: @""];
		}
		if ([[node.objectType valueType] dataType].family == ORMDataTypeTemporal) {
			[temporal addObject:node.identifier ?: @""];
		}
	}
	unichar wanted = 'N';
	ORMQueryExpression *odd = expression != nil ? [expression wrongKindWithNumeric:numeric temporal:temporal wanted:&wanted] : nil;
	unichar gives = expression != nil ? [expression kindWithNumeric:numeric temporal:temporal] : '?';
	ORMQueryNode *first = [byId objectForKey:[[expression nodeIds] firstObject] ?: @""];
	ORMObjectType *of = *type ?: [first.objectType valueType];
	NSString *refused = expression.kind == ORMQueryExpressionAggregate
		? [expression refusalAsAggregateUnder:under byId:byId numeric:numeric given:*type] : nil;
	if (expression == nil) {
		why = [NSString stringWithFormat:@"\"%@\" is no value: %@.", text ?: @"", why];
	} else if (refused != nil) {
		why = refused;
	} else if (odd != nil) {
		why = [NSString stringWithFormat:wanted == 'N' ? @"%@ is not a number, and arithmetic is of numbers."
		                                               : @"%@ is not a moment or a date, which it is used as.",
		                                 [odd textWithDesignations:[view designationsById]]];
	} else if (of == nil || of.kind != ORMValueType) {
		why = of == nil ? @"A value node is of a value type: name one." : [NSString stringWithFormat:@"%@ is no value type.", of.name];
	} else if (gives == 'N' && ![of.dataType isNumeric]) {
		why = [NSString stringWithFormat:@"It computes a number, and %@ is not one: name the value type it is of.", of.name];
	} else if (gives == 'T' && of.dataType.family != ORMDataTypeTemporal) {
		why = [NSString stringWithFormat:@"It computes a moment or a date, and %@ is not one.", of.name];
	}
	if (why != nil) {
		if (reason != NULL) {
			*reason = why;
		}
		return nil;
	}
	*type = of;
	return expression;
}

- (NSString *)addValueNamed:(NSString *)name
                         to:(NSString *)nodeId
                 expression:(NSString *)text
                       type:(NSString *)valueTypeId
                     reason:(NSString **)reason
{
	ORMQueryPart *node = [_editor.model storedQueryPartWithId:nodeId step:NO];
	ORMStoredQuery *query = [_editor.model storedQueryOfPart:node];
	ORMQuery *view = query != nil ? [ORMQuery queryOf:query model:_editor.model] : nil;
	ORMObjectType *type = valueTypeId != nil ? [_editor.model elementWithId:valueTypeId] : nil;
	NSString *why = nil;
	if (node == nil || node.isValue || view == nil) {
		why = node.isValue ? @"A value node is under a node a step reaches, or the root." : @"There is no such node.";
	} else if (!ORMIsValueName(name) || [[ORMQueryExpression functionArities] objectForKey:name] != nil) {
		why = [NSString stringWithFormat:@"\"%@\" is no name for a value: a word, not a function's.", name ?: @""];
	} else if ([[view designationsById] allKeysForObject:name].count > 0) {
		why = [NSString stringWithFormat:@"A node of the query is %@ already.", name];
	} else if (valueTypeId != nil && ![type isKindOfClass:[ORMObjectType class]]) {
		why = @"There is no such value type.";
	}
	ORMQueryExpression *expression = nil;
	if (why == nil) {
		/* After what the node's steps reach and its value nodes. */
		ORMQueryNode *under = nil;
		for (ORMQueryNode *each in [view nodes]) {
			under = [each.identifier isEqualToString:nodeId] ? each : under;
		}
		NSMutableArray *subtree = [NSMutableArray array];
		[view collect:under into:subtree];
		NSUInteger end = [[view nodes] indexOfObjectIdenticalTo:under] + [subtree count];
		expression = [self expression:text inQuery:view under:under before:end type:&type reason:&why];
	}
	if (why != nil) {
		if (reason != NULL) {
			*reason = why;
		}
		return nil;
	}
	ORMQueryPart *value = [[ORMQueryPart alloc] init];
	value.isValue = YES;
	value.identifier = ORMNewId();
	value.name = name;
	value.expression = [expression canonicalText];
	value.ref = type.identifier;
	[_editor modelChange:@"Add Query Value" with:^{
		[self->_editor willChange:query];
		[node addPart:value];
		[self->_editor wrote:query];
	}];
	return value.identifier;
}

- (BOOL)setExpression:(NSString *)text ofValue:(NSString *)valueId reason:(NSString **)reason
{
	ORMQueryPart *value = [_editor.model storedQueryPartWithId:valueId step:NO];
	ORMStoredQuery *query = [_editor.model storedQueryOfPart:value];
	ORMQuery *view = query != nil && value.isValue ? [ORMQuery queryOf:query model:_editor.model] : nil;
	ORMObjectType *type = [_editor.model elementWithId:value.ref ?: @""];
	NSUInteger end = NSNotFound;
	NSArray *nodes = [view nodes];
	for (NSUInteger i = 0; i < [nodes count]; i++) {
		end = [[[nodes objectAtIndex:i] identifier] isEqualToString:valueId] ? i : end;
	}
	NSString *why = view == nil || end == NSNotFound ? @"There is no such value node." : nil;
	ORMQueryNode *under = why == nil ? [(ORMQueryNode *)[nodes objectAtIndex:end] valueOf] : nil;
	ORMQueryExpression *expression = why == nil
		? [self expression:text inQuery:view under:under before:end type:&type reason:&why] : nil;
	if (expression == nil) {
		if (reason != NULL) {
			*reason = why;
		}
		return NO;
	}
	NSString *canonical = [expression canonicalText];
	if (![canonical isEqualToString:value.expression]) {
		[self change:@"Set Query Value" part:value with:^{
			value.expression = canonical;
		}];
	}
	return YES;
}

- (BOOL)removeValue:(NSString *)valueId reason:(NSString **)reason
{
	ORMQueryPart *value = [_editor.model storedQueryPartWithId:valueId step:NO];
	ORMStoredQuery *query = [_editor.model storedQueryOfPart:value];
	NSString *why = query == nil || !value.isValue ? @"There is no such value node." : nil;
	for (ORMQueryPart *part in why == nil ? [query.root tree] : @[]) {
		ORMQueryExpression *expression = part.isValue && part != value
			? [ORMQueryExpression expressionWithCanonicalText:part.expression reason:NULL] : nil;
		BOOL uses = [[expression nodeIds] containsObject:valueId];
		for (NSString *key in ORMNodeReferences()) {
			uses = uses || [[part valueForKey:key] isEqualToString:valueId];
		}
		if (uses) {
			why = [NSString stringWithFormat:@"%@ is used by another node of the query.", value.name];
			break;
		}
	}
	if (why == nil && [query.of isEqualToString:valueId]) {
		why = [NSString stringWithFormat:@"%@ is what the query calculates.", value.name];
	}
	if (why != nil) {
		if (reason != NULL) {
			*reason = why;
		}
		return NO;
	}
	[self change:@"Remove Query Value" part:value with:^{
		[value detach];
	}];
	return YES;
}

@end

@implementation ORMQueryPart (ORMQuery)

/* The object type at a node of a query read from a rule. */
- (ORMObjectType *)ruleObjectTypeIn:(ORMModel *)model
{
	id element = [model elementWithId:self.roleId ?: self.ref];
	return [element isKindOfClass:[ORMRole class]] ? [(ORMRole *)element player] : element;
}

/* Every reference to a node of the tree, from one id to another. */
- (void)renameNode:(NSString *)from to:(NSString *)to
{
	for (ORMQueryPart *part in [self tree]) {
		for (NSString *key in ORMNodeReferences()) {
			if ([[part valueForKey:key] isEqualToString:from]) {
				[part setValue:to forKey:key];
			}
		}
		ORMQueryExpression *expression = part.expression != nil
			? [ORMQueryExpression expressionWithCanonicalText:part.expression reason:NULL] : nil;
		if ([[expression nodeIds] containsObject:from]) {
			part.expression = [[expression expressionRenaming:from to:to] canonicalText];
		}
	}
}

/* The derivation's tree re-rooted at the node: each step on the way up
 * reversed, the node above going under it. Only a plain binary step
 * reverses: nil and why otherwise. */
- (ORMQueryPart *)rerootedIn:(ORMModel *)model whyNot:(NSString **)why
{
	NSMutableArray *path = [NSMutableArray array];
	for (ORMQueryPart *node = self; [node parent].isStep;) {
		ORMQueryPart *step = [node parent];
		ORMQueryPart *above = [step parent];
		BOOL plain = [[step nodes] count] == 1;
		for (NSString *key in ORMStepQualifiers()) {
			plain = plain && [step valueForKey:key] == nil;
		}
		if (!plain || [above.combine isEqualToString:@"Or"]) {
			*why = @"its rule goes there through a step that is not one plain binary step";
			return nil;
		}
		/* The roles as the rule has them, before any is turned around. */
		[path addObject:@[ node, step, above, node.roleId ?: @"", step.roleId ?: @"" ]];
		node = above;
	}
	for (NSArray *edge in path) {
		ORMQueryPart *node = [edge objectAtIndex:0];
		ORMQueryPart *step = [edge objectAtIndex:1];
		ORMQueryPart *above = [edge objectAtIndex:2];
		NSString *nodeRole = [edge objectAtIndex:3];
		NSString *aboveRole = [edge objectAtIndex:4];
		[above detach];
		[step detach];
		/* Taken from its step; one turned around already stays where the
		 * last turn put it. */
		if ([node parent] == step) {
			[node detach];
		}
		/* The same step the other way: entered by the node's role, the
		 * node above reached by the step's. */
		step.roleId = nodeRole;
		above.ref = nil;
		above.roleId = aboveRole;
		[step addPart:above];
		[node addPart:step];
	}
	if ([path count] > 0) {
		ORMRole *role = [model elementWithId:[[path firstObject] objectAtIndex:3]];
		self.roleId = nil;
		self.ref = role.player.identifier;
	}
	return self;
}

/* How many of the tree's parts have the label. */
- (NSUInteger)usesOfLabel:(NSString *)label
{
	NSUInteger uses = 0;
	for (ORMQueryPart *part in [self tree]) {
		uses += [part.label isEqualToString:label] ? 1 : 0;
	}
	return uses;
}

/* The tree's label, wherever it is, another: the same object for both. */
- (void)relabel:(NSString *)from to:(NSString *)to
{
	for (ORMQueryPart *part in [self tree]) {
		if ([part.label isEqualToString:from]) {
			part.label = to;
		}
	}
}

/* A derivation's node become the query's: the query's label, the rule's
 * nodes of the same label with it; the rule's own label kept only where
 * another of its nodes is the same object by it. */
- (void)mergeLabelOf:(ORMQueryPart *)theirs as:(NSString *)ours into:(ORMQueryPart *)into
{
	NSString *label = theirs.label;
	if ([ours length] > 0) {
		if (label != nil) {
			[self relabel:label to:ours];
		}
		into.label = ours;
	} else if (label != nil && [self usesOfLabel:label] < 2) {
		into.label = nil;
	} else {
		into.label = label;
	}
}

/* Whether the node's steps are alternatives. */
- (BOOL)combinesWithOr
{
	return [self.combine isEqualToString:@"Or"];
}

/* A derivation's tree made the query's own: fresh ids, its labels apart
 * from the query's, nothing it lists or sorts by but what the query's
 * nodes say. */
- (void)freshenFor:(NSString *)name round:(NSUInteger)round
{
	for (ORMQueryPart *part in [self tree]) {
		NSString *was = part.identifier;
		/* The same each time, so that what is made of it is: its own id,
		 * apart by the round. */
		NSString *now = was != nil ? [NSString stringWithFormat:@"%@_%lu", was, (unsigned long)round] : ORMNewId();
		part.identifier = now;
		if (was != nil) {
			[self renameNode:was to:now];
		}
		if ([part.label length] > 0) {
			part.label = [NSString stringWithFormat:@"%@ (%@ %lu)", part.label, name, (unsigned long)round];
		}
		if ([part.name length] > 0) {
			part.name = [NSString stringWithFormat:@"%@ (%@ %lu)", part.name, name, (unsigned long)round];
		}
		part.projected = nil;
		part.forRole = nil;
		part.sort = nil;
	}
}

/* A derived subtype's rule grafted on the node, an instance of its
 * supertype: what the rule says of its root, said of the node, and its
 * steps the node's. Why not, where not. */
- (NSString *)graftRuleOf:(ORMObjectType *)subtype rule:(ORMStoredQuery *)rule name:(NSString *)name round:(NSUInteger)round
{
	ORMQueryPart *tree = [rule.root copy];
	[tree freshenFor:name round:round];
	if ([[tree steps] count] > 0 && [self combinesWithOr] && [[self steps] count] > 0) {
		return [NSString stringWithFormat:@"%@ is met where steps are combined with or, which its rule's cannot be.",
		                                  subtype.name];
	}
	for (NSString *key in @[ @"comparison", @"value", @"compareTo" ]) {
		NSString *value = [tree valueForKey:key];
		if (value == nil) {
			continue;
		}
		if ([self valueForKey:key] != nil && ![[self valueForKey:key] isEqualToString:value]) {
			return [NSString stringWithFormat:@"%@ says more of its root than the query can take with it.", name];
		}
		[self setValue:value forKey:key];
	}
	[tree mergeLabelOf:tree as:self.label into:self];
	[tree renameNode:tree.identifier to:self.identifier];
	for (ORMQueryPart *step in [[tree steps] arrayByAddingObjectsFromArray:[tree values]]) {
		[step detach];
		[self addPart:step];
	}
	return nil;
}

/* "is Cost", from a node of its supertype, to a subtype derived by a
 * rule; or "is MeteredEvent", from a node of a subtype of it: no step,
 * the same object, the subtype's rule and what the query says of the
 * subtype said of the node. With not, maybe or a count, the rule's one
 * step carries it, where the rule is one step and the query says nothing
 * more of the subtype. Why not, where not. */
- (NSString *)expandSubtypeStepTo:(ORMObjectType *)subtype rule:(ORMStoredQuery *)rule name:(NSString *)name round:(NSUInteger)round model:(ORMModel *)model
{
	ORMQueryPart *from = [self parent];
	ORMQueryPart *node = [[self nodes] firstObject];
	if (from == nil || node == nil) {
		return [NSString stringWithFormat:@"\"is %@\" is no step from a node.", subtype.name];
	}
	BOOL qualified = NO;
	for (NSString *key in ORMStepQualifiers()) {
		qualified = qualified || [self valueForKey:key] != nil;
	}
	/* A maybe, and nothing else said of the step: what is said beneath, each
	 * a maybe of its own from the same object, the rule no condition (a
	 * form's part of a derived subtype: a cost's charge, where there is one). */
	BOOL maybe = [self.operatorName isEqualToString:@"Maybe"];
	for (NSString *key in ORMStepQualifiers()) {
		maybe = maybe && ([key isEqualToString:@"operatorName"] || [self valueForKey:key] == nil);
	}
	BOOL said = NO;
	for (NSString *key in @[ @"projected", @"comparison", @"value", @"compareTo", @"sort" ]) {
		said = said || [node valueForKey:key] != nil;
	}
	if (maybe && !said && ([[node steps] count] > 0 || [[node values] count] > 0)) {
		if ([node.label length] > 0) {
			[from mergeLabelOf:node as:from.label into:from];
		}
		[from renameNode:node.identifier to:from.identifier];
		NSUInteger at = [self index];
		[self detach];
		for (ORMQueryPart *each in [[node steps] arrayByAddingObjectsFromArray:[node values]]) {
			[each detach];
			if (each.isStep && each.operatorName == nil) {
				each.operatorName = @"Maybe";
			}
			[from insertPart:each atIndex:at++];
		}
		return nil;
	}
	if (qualified) {
		BOOL bare = [[node steps] count] == 0 && [[node values] count] == 0;
		for (NSString *key in @[ @"projected", @"comparison", @"value", @"compareTo", @"sort", @"label" ]) {
			bare = bare && [node valueForKey:key] == nil;
		}
		BOOL oneStep = [[rule.root steps] count] == 1 && [[rule.root values] count] == 0;
		for (NSString *key in @[ @"comparison", @"value", @"compareTo" ]) {
			oneStep = oneStep && [rule.root valueForKey:key] == nil;
		}
		if (!bare || !oneStep) {
			return [NSString stringWithFormat:@"\"is %@\" is gone through with not, maybe or a count, and %@", subtype.name,
			                                  !bare ? @"the query says more of it there."
			                                        : @"its rule is not one step."];
		}
		NSUInteger at = [self index];
		[from renameNode:node.identifier to:from.identifier];
		[self detach];
		NSString *why = [from graftRuleOf:subtype rule:rule name:name round:round];
		if (why != nil) {
			return why;
		}
		/* The rule's step, appended last, where the step was, carrying it. */
		ORMQueryPart *grafted = [[from steps] lastObject];
		[grafted detach];
		for (NSString *key in ORMStepQualifiers()) {
			[grafted setValue:[self valueForKey:key] forKey:key];
		}
		[from insertPart:grafted atIndex:at];
		return nil;
	}
	/* What the query says of the subtype's node, said of the same object. */
	for (NSString *key in @[ @"projected", @"comparison", @"value", @"compareTo", @"sort" ]) {
		NSString *value = [node valueForKey:key];
		if (value != nil && [from valueForKey:key] != nil && ![[from valueForKey:key] isEqualToString:value]) {
			return [NSString stringWithFormat:@"%@ and its supertype are said different things of.", subtype.name];
		}
		if (value != nil) {
			[from setValue:value forKey:key];
		}
	}
	if ([node.label length] > 0) {
		[from mergeLabelOf:node as:from.label into:from];
	}
	[from renameNode:node.identifier to:from.identifier];
	[self detach];
	for (ORMQueryPart *each in [[node steps] arrayByAddingObjectsFromArray:[node values]]) {
		[each detach];
		[from addPart:each];
	}
	return [from graftRuleOf:subtype rule:rule name:name round:round];
}

/* The subtype a part brings in that a rule derives and does not store: a
 * query's root of it, or a step to it from its supertype, or from a
 * subtype of it ("Each FillUp is a MeteredEvent": an asserted subtype of
 * a derived one is one by the rule). */
- (ORMObjectType *)derivedSubtypeIn:(ORMModel *)model
{
	ORMObjectType *type = nil;
	if (!self.isStep && [self parent] == nil) {
		type = [model elementWithId:self.ref];
	} else if (self.isStep) {
		ORMFactType *fact = [model elementWithId:self.ref];
		ORMRole *entry = [model elementWithId:self.roleId];
		if ([fact isKindOfClass:[ORMFactType class]] && fact.kind == ORMFactTypeSubtype
		    && (entry.isSupertypeMetaRole || entry.isSubtypeMetaRole)) {
			type = [[entry oppositeRole] player];
		}
	}
	ORMDerivationRule *rule = [type isKindOfClass:[ORMObjectType class]] ? [type derivationRule] : nil;
	return rule != nil && !rule.isStored ? type : nil;
}

/* The step through a derived fact type put as its derivation's path,
 * under the node it is from. nil when done; why otherwise. */
- (NSString *)expandThrough:(ORMFactType *)fact derivation:(ORMQuery *)derivation rule:(ORMStoredQuery *)rule round:(NSUInteger)round model:(ORMModel *)model
{
	NSString *what = [fact displayText];
	ORMQueryPart *from = [self parent];
	ORMQueryPart *tree = [rule.root copy];
	NSArray *all = [tree tree];
	/* Its columns, in the order the planner lists them: the fact type's
	 * roles. */
	NSMutableArray *columns = [NSMutableArray array];
	for (ORMQueryPart *part in all) {
		if (!part.isStep && [part.projected isEqualToString:@"true"]) {
			[columns addObject:part];
		}
	}
	NSArray *roles = [fact visibleRoles];
	NSArray *ordered = [derivation derivedColumns];
	if (ordered == nil || [columns count] != [roles count]) {
		return [NSString stringWithFormat:@"\"%@\" is derived by %@, which does not list one of each of its roles.", what,
		                                  derivation.name];
	}
	/* In the order of the roles, as the query says. */
	NSMutableArray *byRole = [NSMutableArray array];
	for (ORMQueryNode *node in ordered) {
		for (ORMQueryPart *column in columns) {
			if ([column.identifier isEqualToString:node.identifier]) {
				[byRole addObject:column];
			}
		}
	}
	if ([byRole count] != [roles count]) {
		return [NSString stringWithFormat:@"\"%@\" is derived by %@, which does not list one of each of its roles.", what,
		                                  derivation.name];
	}
	columns = byRole;
	[tree freshenFor:derivation.name round:round];
	NSUInteger entry = ORMIndexOfRole(roles, self.roleId);
	if (entry == NSNotFound) {
		return [NSString stringWithFormat:@"\"%@\" is gone through by a role it does not show.", what];
	}
	if ([[columns objectAtIndex:entry] isValue]) {
		return [NSString stringWithFormat:@"\"%@\" is gone through from a role its rule computes, which no step starts "
		                                  @"from.",
		                                  what];
	}
	NSString *why = nil;
	ORMQueryPart *root = [[columns objectAtIndex:entry] rerootedIn:model whyNot:&why];
	if (root == nil) {
		return [NSString stringWithFormat:@"\"%@\" cannot be gone through from there: %@.", what, why];
	}
	/* The node the step is from is the column it enters by. Steps meet
	 * there: the rule's with the query's others, which an or keeps apart
	 * only where one side has but one. */
	NSArray *moved = [root steps];
	NSUInteger beside = [[from steps] count] - 1;
	if ([moved count] > 1 && [from combinesWithOr] != [root combinesWithOr]) {
		if (beside > 0) {
			return [NSString stringWithFormat:@"\"%@\" is gone through where steps are combined with or, and its rule "
			                                  @"has several steps there, combined otherwise.",
			                                  what];
		}
		from.combine = root.combine;
	}
	[tree mergeLabelOf:root as:from.label into:from];
	for (NSString *key in @[ @"comparison", @"value", @"compareTo" ]) {
		NSString *value = [root valueForKey:key];
		if (value == nil) {
			continue;
		}
		if ([from valueForKey:key] != nil && ![[from valueForKey:key] isEqualToString:value]) {
			return [NSString stringWithFormat:@"\"%@\" says more of %@ than the query can take with it.", what,
			                                  [roles[entry] player].name];
		}
		[from setValue:value forKey:key];
	}
	[tree renameNode:root.identifier to:from.identifier];
	/* The step's other nodes are the other columns: what the query says
	 * of each, with what the rule says. */
	for (ORMQueryPart *node in [self nodes]) {
		NSUInteger index = ORMIndexOfRole(roles, node.roleId);
		if (index == NSNotFound || index == entry) {
			continue;
		}
		ORMQueryPart *column = [columns objectAtIndex:index];
		NSArray *more = [node steps];
		NSArray *its = [column steps];
		if (column.isValue && [more count] > 0) {
			return [NSString stringWithFormat:@"\"%@\" is gone through to %@, which its rule computes: no step goes on "
			                                  @"from it.",
			                                  what, [roles[index] player].name];
		}
		if ([more count] > 0 && [its count] > 0 && ([node combinesWithOr] || [column combinesWithOr])
		    && !([more count] == 1 && [its count] == 1)) {
			return [NSString stringWithFormat:@"\"%@\" is gone through to %@, whose steps there are combined with or.",
			                                  what, [roles[index] player].name];
		}
		[tree mergeLabelOf:column as:node.label into:column];
		for (NSArray *attribute in ORMQueryPartAttributes()) {
			NSString *key = [attribute lastObject];
			NSString *value = [node valueForKey:key];
			if (value == nil || [key isEqualToString:@"roleId"] || [key isEqualToString:@"label"]
			    || [key isEqualToString:@"combine"]) {
				continue;
			}
			NSString *theirs = [column valueForKey:key];
			if (theirs != nil && ![theirs isEqualToString:value]) {
				return [NSString stringWithFormat:@"\"%@\" says more of %@ than the query can take with it.", what,
				                                  [roles[index] player].name];
			}
			[column setValue:value forKey:key];
		}
		[tree renameNode:column.identifier to:node.identifier];
		column.identifier = node.identifier;
		if ([its count] == 0) {
			column.combine = node.combine;
		}
		for (ORMQueryPart *each in [more arrayByAddingObjectsFromArray:[node values]]) {
			[column addPart:each];
		}
	}
	/* The rule's steps from the entry column go under the node, where the
	 * step was; the step's not, maybe or count with them, where there is
	 * one to carry it. */
	BOOL qualified = NO;
	for (NSString *key in ORMStepQualifiers()) {
		qualified = qualified || [self valueForKey:key] != nil;
	}
	if (qualified && [moved count] != 1) {
		return [NSString stringWithFormat:@"\"%@\" is gone through with not, maybe or a count, and its rule branches "
		                                  @"there.",
		                                  what];
	}
	NSUInteger at = [self index];
	for (ORMQueryPart *each in moved) {
		[each detach];
		for (NSString *key in qualified ? ORMStepQualifiers() : @[]) {
			[each setValue:[self valueForKey:key] forKey:key];
		}
		[from insertPart:each atIndex:at++];
	}
	/* And its value nodes, the node's now. */
	for (ORMQueryPart *each in [root values]) {
		[from addPart:each];
	}
	[self detach];
	return nil;
}

/* Fresh ids for a copy of a part and all under it, what is under it
 * named by them; its labels kept, the same objects by them as before. */
- (void)freshenIdsForRound:(NSUInteger)round
{
	for (ORMQueryPart *part in [self tree]) {
		NSString *was = part.identifier;
		part.identifier = was != nil ? [NSString stringWithFormat:@"%@_or%lu", was, (unsigned long)round] : ORMNewId();
		if (was != nil) {
			[self renameNode:was to:part.identifier];
		}
	}
}

/* A step through a fact type partly derived and not stored: its facts
 * entered (the step as it is, kept, the rows stored) or derived (its
 * rule's path, beside it). Under a not, neither: each negated, both
 * holding. Else either: an or, where the node's steps are alternatives
 * already or this is its only one, and nothing under it listed or sorted
 * (the rule's side would list none of it). Why not, where not. */
- (NSString *)expandPartlyThrough:(ORMFactType *)fact derivation:(ORMQuery *)derivation rule:(ORMStoredQuery *)rule round:(NSUInteger)round model:(ORMModel *)model kept:(NSMutableSet *)kept
{
	NSString *what = [fact displayText];
	ORMQueryPart *from = [self parent];
	BOOL negated = [self.operatorName isEqualToString:@"Not"];
	for (NSString *key in ORMStepQualifiers()) {
		if ([self valueForKey:key] != nil && !(negated && [key isEqualToString:@"operatorName"])) {
			return [NSString stringWithFormat:@"\"%@\" is partly derived and not stored: queries go through it "
			                                  @"plainly or with not, not with maybe or a count.",
			                                  what];
		}
	}
	BOOL alone = [[from steps] count] == 1;
	if (negated && [from combinesWithOr] && !alone) {
		return [NSString stringWithFormat:@"\"%@\" is partly derived and not stored: queries go through it with not "
		                                  @"where steps are combined with and.",
		                                  what];
	}
	if (!negated) {
		for (ORMQueryPart *part in [self tree]) {
			if (part.projected != nil || part.sort != nil) {
				return [NSString stringWithFormat:@"\"%@\" is partly derived and not stored: what is listed or "
				                                  @"sorted past it is not.",
				                                  what];
			}
		}
		if (!alone && ![from combinesWithOr]) {
			return [NSString stringWithFormat:@"\"%@\" is partly derived and not stored: queries go through it "
			                                  @"where steps are alternatives, or with not.",
			                                  what];
		}
	}
	ORMQueryPart *derived = [self copy];
	[derived freshenIdsForRound:round];
	[from insertPart:derived atIndex:[self index] + 1];
	[kept addObject:self.identifier];
	if (!negated) {
		from.combine = @"Or";
	} else if (alone) {
		from.combine = nil;
	}
	return [derived expandThrough:fact derivation:derivation rule:rule round:round model:model];
}

/* How many of the tree's nodes are listed. */
- (NSUInteger)listedCount
{
	NSUInteger listed = 0;
	for (ORMQueryPart *part in [self tree]) {
		listed += !part.isStep && [part.projected isEqualToString:@"true"] ? 1 : 0;
	}
	return listed;
}

/* What makes listed nodes under the part one column across alternatives:
 * each one's object type and label. */
- (NSSet<NSString *> *)unionKeysUnder
{
	NSMutableSet *keys = [NSMutableSet set];
	for (ORMQueryPart *each in [self tree]) {
		if (!each.isStep && [each.projected isEqualToString:@"true"] && [each.label length] > 0) {
			[keys addObject:[NSString stringWithFormat:@"%@ %@", each.ref ?: @"", each.label]];
		}
	}
	return keys;
}

/* What a step says beyond going on to its node: nil for nothing (and),
 * else its operator ("Not", "Maybe"), or "Count" for a count or an
 * aggregate. */
- (NSString *)stepKind
{
	NSString *kind = nil;
	for (NSString *key in ORMStepQualifiers()) {
		id value = [self valueForKey:key];
		if (value == nil || ([key isEqualToString:@"operatorName"] && [value isEqualToString:@"And"])) {
			continue;
		}
		kind = [key isEqualToString:@"operatorName"] && ![value isEqualToString:@"Or"] ? value : kind ?: @"Count";
	}
	return kind;
}

/* The steps on the way from the root down to the part that say more than
 * and (-stepKind). */
- (NSArray<ORMQueryPart *> *)qualifiedStepsAbove
{
	NSMutableArray *steps = [NSMutableArray array];
	for (ORMQueryPart *at = self; at != nil; at = [at parent]) {
		if (at.isStep && [at stepKind] != nil) {
			[steps insertObject:at atIndex:0];
		}
	}
	return steps;
}

/* A node's object type and label, what makes two nodes one object; nil
 * for one with no label. */
- (NSString *)labelKey
{
	return !self.isStep && [self.label length] > 0 ? [NSString stringWithFormat:@"%@ %@", self.ref ?: @"", self.label] : nil;
}

/* Alternatives that say a node of the same label, which no node but theirs
 * has: an object each finds, not one object of them all ("works at a
 * garage that keeps or services a car"). Each alternative's its own label,
 * where the alternatives do not list it on the way down plain steps (where
 * they do, the query's rows are theirs together: -unionVariantsBlocked:outer:).
 * Whether any was. */
- (BOOL)separateAlternativeLabels
{
	BOOL changed = NO;
	for (ORMQueryPart *part in [self tree]) {
		if (part.isStep || ![part combinesWithOr] || [[part steps] count] < 2) {
			continue;
		}
		NSArray *qualified = [part qualifiedStepsAbove];
		BOOL unlisted = [[qualified valueForKey:@"operatorName"] containsObject:@"Not"];
		/* Each label key's alternatives, and whether one lists it. */
		NSCountedSet *seen = [[NSCountedSet alloc] init];
		NSMutableSet *listed = [NSMutableSet set];
		NSMutableSet *inside = [NSMutableSet set];
		for (ORMQueryPart *step in [part steps]) {
			NSMutableSet *keys = [NSMutableSet set];
			for (ORMQueryPart *each in [step tree]) {
				NSString *key = [each labelKey];
				if (key != nil) {
					[keys addObject:key];
					[inside addObject:[NSValue valueWithNonretainedObject:each]];
					if (!unlisted && [each.projected isEqualToString:@"true"]) {
						[listed addObject:key];
					}
				}
			}
			for (NSString *key in keys) {
				[seen addObject:key];
			}
		}
		/* Those another node outside the alternatives has too are that
		 * node's object, met again. */
		NSMutableSet *outside = [NSMutableSet set];
		for (ORMQueryPart *each in [self tree]) {
			NSString *key = [each labelKey];
			if (key != nil && ![inside containsObject:[NSValue valueWithNonretainedObject:each]]) {
				[outside addObject:key];
			}
		}
		NSUInteger i = 0;
		for (ORMQueryPart *step in [part steps]) {
			i++;
			for (ORMQueryPart *each in [step tree]) {
				NSString *key = [each labelKey];
				if (key != nil && [seen countForObject:key] > 1 && ![outside containsObject:key] && ![listed containsObject:key]) {
					each.label = [NSString stringWithFormat:@"%@ (or %lu)", each.label, (unsigned long)i];
					changed = YES;
				}
			}
		}
	}
	return changed;
}

/* The first node whose steps are alternatives that list the same node (of
 * its object type, by its label) in two of them: their rows together are
 * the query's. Under a not, nothing is listed, and they are not. Under one
 * maybe, outer is that step's id: an object's row with none of what is
 * under it is the query's only where no alternative has one with some
 * (-[ORMQueryPlan outerColumns]). Under more, or a count, blocked says
 * why. nil for none. */
- (ORMQueryPart *)unionNodeBlocked:(NSString **)blocked outer:(NSString **)outer
{
	for (ORMQueryPart *part in [self tree]) {
		if (part.isStep || ![part combinesWithOr] || [[part steps] count] < 2) {
			continue;
		}
		NSArray *qualified = [part qualifiedStepsAbove];
		if ([[qualified valueForKey:@"operatorName"] containsObject:@"Not"]) {
			continue;
		}
		NSCountedSet *seen = [[NSCountedSet alloc] init];
		for (ORMQueryPart *step in [part steps]) {
			for (NSString *key in [step unionKeysUnder]) {
				[seen addObject:key];
			}
		}
		for (NSString *key in seen) {
			if ([seen countForObject:key] < 2) {
				continue;
			}
			ORMQueryPart *maybe = [qualified firstObject];
			if ([qualified count] > 1 || (maybe != nil && ![[maybe stepKind] isEqualToString:@"Maybe"])) {
				*blocked = @"Its alternatives list one node under more than one maybe, or a count, which is not run yet.";
				return nil;
			}
			if (maybe != nil) {
				*outer = maybe.identifier;
			}
			return part;
		}
	}
	return nil;
}

/* Where the part is in its tree: the index of each part on the way down. */
- (NSArray<NSNumber *> *)indexPath
{
	NSMutableArray *path = [NSMutableArray array];
	for (ORMQueryPart *at = self; [at parent] != nil; at = [at parent]) {
		[path insertObject:@([at index]) atIndex:0];
	}
	return path;
}

- (ORMQueryPart *)partAtIndexPath:(NSArray<NSNumber *> *)path
{
	ORMQueryPart *at = self;
	for (NSNumber *index in path) {
		at = [at.parts objectAtIndex:[index unsignedIntegerValue]];
	}
	return at;
}

/* The node of the tree by its id, not a step; nil for none. */
- (ORMQueryPart *)nodeWithId:(NSString *)identifier
{
	for (ORMQueryPart *part in [self tree]) {
		if (!part.isStep && [part.identifier isEqualToString:identifier ?: @""]) {
			return part;
		}
	}
	return nil;
}

/* A step through a fact type derived by alternatives (-alternativeRulesFor:):
 * a copy of it for each, each put as its rule's path, the step kept beside
 * them for the facts entered where the fact type is partly derived. Without
 * a not, any holds: the node's steps alternatives, where they are already
 * or the step is its only one, nothing past it listed or sorted. Under a
 * not, none does: each negated, side by side. Why not, where not. */
- (NSString *)expandAlternativesThrough:(ORMFactType *)fact rules:(NSArray<ORMStoredQuery *> *)rules round:(NSUInteger)round model:(ORMModel *)model kept:(NSMutableSet *)kept
{
	NSString *what = [fact displayText];
	ORMQueryPart *from = [self parent];
	BOOL negated = [self.operatorName isEqualToString:@"Not"];
	for (NSString *key in ORMStepQualifiers()) {
		if ([self valueForKey:key] != nil && !(negated && [key isEqualToString:@"operatorName"])) {
			return [NSString stringWithFormat:@"\"%@\" is derived by alternatives: queries go through it plainly or with "
			                                  @"not, not with maybe or a count.",
			                                  what];
		}
	}
	BOOL alone = [[from steps] count] == 1;
	if (negated && [from combinesWithOr] && !alone) {
		return [NSString stringWithFormat:@"\"%@\" is derived by alternatives: queries go through it with not where "
		                                  @"steps are combined with and.",
		                                  what];
	}
	if (!negated) {
		for (ORMQueryPart *part in [self tree]) {
			if (part.projected != nil || part.sort != nil) {
				return [NSString stringWithFormat:@"\"%@\" is derived by alternatives: what is listed or sorted past it "
				                                  @"is not.",
				                                  what];
			}
		}
		if (!alone && ![from combinesWithOr]) {
			return [NSString stringWithFormat:@"\"%@\" is derived by alternatives: queries go through it where steps are "
			                                  @"alternatives, or with not.",
			                                  what];
		}
	}
	NSUInteger at = [self index];
	NSMutableArray *copies = [NSMutableArray array];
	for (NSUInteger i = 0; i < [rules count]; i++) {
		ORMQueryPart *derived = [self copy];
		[derived freshenIdsForRound:round * 100 + i];
		[from insertPart:derived atIndex:++at];
		[copies addObject:derived];
	}
	if ([fact derivationRule].isPartial) {
		[kept addObject:self.identifier];
	} else {
		[self detach];
	}
	if (!negated) {
		from.combine = @"Or";
	} else if (alone) {
		from.combine = nil;
	}
	for (NSUInteger i = 0; i < [rules count]; i++) {
		ORMStoredQuery *rule = [rules objectAtIndex:i];
		ORMQuery *derivation = [ORMQuery queryOf:rule model:model];
		NSString *why = [[copies objectAtIndex:i] expandThrough:fact derivation:derivation rule:rule round:round * 100 + i model:model];
		if (why != nil) {
			return why;
		}
	}
	return nil;
}

/* Whether a step through a fact type derived by alternatives is gone
 * through by a query of its own for each (-expansionsIn:notes:depth:kept:), not in place
 * (-expandAlternativesThrough:rules:round:model:kept:): plainly, on a plain way down, where what is
 * past it is listed or sorted, or it is beside steps it is and-ed with. */
- (BOOL)splitsThrough:(ORMFactType *)fact
{
	ORMQueryPart *from = [self parent];
	if ([self stepKind] != nil || [[self qualifiedStepsAbove] count] > 0) {
		return NO;
	}
	for (ORMQueryPart *part in [self tree]) {
		if (part.projected != nil || part.sort != nil) {
			return YES;
		}
	}
	return [[from steps] count] > 1 && ![from combinesWithOr];
}

/* Whether the node is the step's parent or above it. */
- (BOOL)isAbove:(ORMQueryPart *)step
{
	for (ORMQueryPart *at = [step parent]; at != nil; at = [at parent]) {
		if (at == self) {
			return YES;
		}
	}
	return NO;
}

@end

@implementation ORMRole (ORMQuery)

/* A step of a query read from a rule, entered by the role: a node for
 * each other role. */
- (ORMQueryPart *)ruleStepWithId:(NSString *)identifier
{
	ORMQueryPart *step = ORMRulePart(YES, identifier);
	step.ref = self.factType.identifier;
	step.roleId = self.identifier;
	for (ORMRole *other in self.factType.roles) {
		if (other == self || other.player.isImplicitBooleanValue) {
			continue;
		}
		ORMQueryPart *node = ORMRulePart(NO, [NSString stringWithFormat:@"%@.%@", identifier, other.identifier]);
		node.roleId = other.identifier;
		[step addPart:node];
	}
	return step;
}

@end

@implementation ORMFactType (ORMQuery)

/* NORMA's rule for the fact type, as a derivation query: the path's root
 * its root node; each role it joins by a step from the node the path is
 * at, a node for each of the fact type's other roles, the one it goes on
 * by where the path then is; each projected node ticked, For the role it
 * is projected as. nil, and why, where the path is not plain. Ids are the
 * path's, so it reads the same each time. */
- (ORMStoredQuery *)ruleQueryWhyNot:(NSString **)why
{
	ORMDerivationRule *rule = [self derivationRule];
	ORMRolePath *path = [rule.paths firstObject];
	if (rule == nil || [rule.paths count] == 0) {
		*why = @"it has no path";
		return nil;
	}
	if ([rule.paths count] > 1 || [path.subPaths count] > 0) {
		*why = @"its path splits";
		return nil;
	}
	if ([rule.calculations count] > 0 || [rule.conditions count] > 0) {
		*why = @"its path calculates";
		return nil;
	}
	if (path.rootObjectType == nil || path.rootIsNegated || path.rootValueConstraint != nil) {
		*why = @"its path's root is not an object type as such";
		return nil;
	}
	NSString *pathId = path.identifier ?: self.identifier;
	ORMStoredQuery *query = [[ORMStoredQuery alloc] init];
	query.identifier = pathId;
	query.name = rule.pathName ?: self.name;
	query.kind = @"Derivation";
	query.of = self.identifier;
	ORMQueryPart *root = ORMRulePart(NO, path.rootId ?: [pathId stringByAppendingString:@".root"]);
	root.ref = path.rootObjectType.identifier;
	query.root = root;
	NSMutableDictionary<NSString *, ORMQueryPart *> *at = [NSMutableDictionary dictionary];
	ORMQueryPart *current = root;
	ORMQueryPart *step = nil;
	for (ORMPathedRole *pathed in path.pathedRoles) {
		ORMRole *role = pathed.role;
		if (role == nil || pathed.isNegated || pathed.valueConstraint != nil || pathed.correlatedWith != nil) {
			*why = @"its path says more of a role than which";
			return nil;
		}
		if (pathed.purpose == ORMPathOuterJoin) {
			*why = @"its path joins where nothing may";
			return nil;
		}
		if (pathed.purpose == ORMPathSameFactType) {
			/* Through a link fact type, NORMA names the role a proxy stands
			 * for (CinemaTickets), or joins by the objectified role and
			 * goes on by the link fact type's (WaiterTips): the step
			 * through the link fact type either way. */
			ORMQueryPart *node = nil;
			for (ORMQueryPart *each in [step nodes]) {
				ORMRole *at = [self.model elementWithId:each.roleId];
				node = at == role || at.proxiedRole == role ? each : node;
			}
			ORMRole *entry = [self.model elementWithId:step.roleId ?: @""];
			for (ORMRole *proxy in node == nil && current == [step parent] ? role.factType.roles : @[]) {
				if (proxy.proxiedRole != nil && proxy.proxiedRole == entry) {
					ORMQueryPart *from = [step parent];
					[step detach];
					step = [proxy ruleStepWithId:step.identifier];
					[from addPart:step];
					node = [[step nodes] firstObject];
				}
			}
			if (node == nil) {
				*why = @"its path goes on by a role of a fact type it is not in";
				return nil;
			}
			current = node;
		} else {
			if (![[ORMQuery rolesFrom:[current ruleObjectTypeIn:self.model]] containsObject:role]) {
				*why = @"its path joins by a role the object type there does not play";
				return nil;
			}
			step = [role ruleStepWithId:[pathed.identifier stringByAppendingString:@".step"]];
			[current addPart:step];
		}
		if (pathed.identifier != nil) {
			[at setObject:current forKey:pathed.identifier];
		}
	}
	for (ORMRole *role in [self visibleRoles]) {
		ORMPathSource *source = [rule.projections objectForKey:role.identifier];
		ORMQueryPart *node = source.kind == ORMPathSourceRoot && source.root == path ? root
			: source.kind == ORMPathSourcePathedRole ? [at objectForKey:source.pathedRole.identifier ?: @""]
			: nil;
		if (node == nil || node.forRole != nil) {
			*why = @"it does not project one point of its path for each role";
			return nil;
		}
		node.projected = @"true";
		node.forRole = role.identifier;
	}
	return query;
}

/* What a derivation is read from: the model's query, or its fact type's
 * NORMA rule. */
- (ORMStoredQuery *)derivationQueryIn:(ORMModel *)model whyNot:(NSString **)why
{
	return [model storedDerivationOf:self.identifier] ?: [self ruleQueryWhyNot:why];
}

@end

@implementation ORMQueryNode (ORMQuery)

/* Whether the node can be a part's column: of the part's player, or its
 * value type. */
- (BOOL)isOfPart:(ORMRole *)part
{
	return self.objectType == part.player || (self.isValue && self.objectType == [part.player valueType]);
}

/* A step's node as the outline names it, above its steps: its type's
 * name, and which of the step's nodes of that type it is where there are
 * several ("Employee (2)"). */
- (NSString *)outlineNameUnder:(ORMQueryStep *)step
{
	NSUInteger same = 0;
	NSUInteger which = 0;
	for (ORMQueryNode *each in step.nodes) {
		if (each.objectType == self.objectType) {
			same++;
			which = each == self ? same : which;
		}
	}
	NSString *name = self.objectType.name ?: @"?";
	return same > 1 ? [NSString stringWithFormat:@"%@ (%lu)", name, (unsigned long)which] : name;
}

@end

@implementation ORMStoredQuery (ORMQuery)

/* A variant of a calculation whose node was in an alternative it leaves
 * out: its node of the same object type and label, which is the same
 * object (the query's in another alternative). */
- (void)keepCalculatedOf:(ORMStoredQuery *)query
{
	ORMQueryPart *calculated = self.of != nil ? [query.root nodeWithId:self.of] : nil;
	if (calculated == nil || [self.root nodeWithId:self.of] != nil || [calculated.label length] == 0) {
		return;
	}
	for (ORMQueryPart *part in [self.root tree]) {
		if (!part.isStep && [part.label isEqualToString:calculated.label] && [part.ref ?: @"" isEqualToString:calculated.ref ?: @""]) {
			self.of = part.identifier;
			return;
		}
	}
}

/* A query whose alternatives list the same node (Asset1 in each of "owned
 * by the User, or in a place a crew of the User's covers"): one query for
 * each alternative, the others left out, each split again where it has
 * such alternatives too; its rows are theirs, together (docs/QUERIES.md,
 * Alternatives that list one node). The query alone where it has none. */
- (NSArray<ORMStoredQuery *> *)unionVariantsBlocked:(NSString **)blocked outer:(NSString **)outer
{
	NSString *maybe = nil;
	ORMQueryPart *at = [self.root unionNodeBlocked:blocked outer:&maybe];
	if (maybe != nil) {
		if (*outer != nil && ![*outer isEqualToString:maybe]) {
			*blocked = @"Its alternatives list one node under maybes apart, which is not run yet.";
			return nil;
		}
		*outer = maybe;
	}
	if (*blocked != nil) {
		return nil;
	}
	if (at == nil) {
		return @[ self ];
	}
	NSArray *path = [at indexPath];
	NSUInteger count = [[at steps] count];
	NSMutableArray *variants = [NSMutableArray array];
	for (NSUInteger i = 0; i < count; i++) {
		ORMStoredQuery *one = [self copy];
		ORMQueryPart *node = [one.root partAtIndexPath:path];
		NSArray *steps = [node steps];
		for (NSUInteger j = 0; j < [steps count]; j++) {
			if (j != i) {
				[[steps objectAtIndex:j] detach];
			}
		}
		node.combine = nil;
		[one keepCalculatedOf:self];
		NSArray *split = [one unionVariantsBlocked:blocked outer:outer];
		if (split == nil) {
			return nil;
		}
		[variants addObjectsFromArray:split];
	}
	return variants;
}

/* A rule whose alternatives list the same node, each listing one node for
 * each role ("a vehicle's owner drives it, or a crew's member drives what
 * lies in the places the crew covers"): a rule for each (-unionVariantsBlocked:outer:).
 * nil for a rule that is not so, or one whose variant does not list one of
 * each role. */
- (NSArray<ORMStoredQuery *> *)alternativeRulesFor:(ORMFactType *)fact
{
	NSString *blocked = nil;
	NSString *outer = nil;
	NSArray *variants = [self unionVariantsBlocked:&blocked outer:&outer];
	if (outer != nil) {
		/* A rule's rows are its facts: none under a maybe is none. */
		return nil;
	}
	if ([variants count] < 2) {
		return nil;
	}
	NSUInteger roles = [[fact visibleRoles] count];
	for (ORMStoredQuery *variant in variants) {
		if ([variant.root listedCount] != roles) {
			return nil;
		}
	}
	return variants;
}

/* The query with its steps through derived fact types put as their rules'
 * paths: one query, or one for each alternative of a rule a step goes
 * through as -splitsThrough: says (and one more for the facts entered of a
 * fact type partly derived), their rows the query's together. The steps of
 * kept are gone through as they are. nil, and why in the notes, where it
 * cannot be. */
- (NSArray<ORMStoredQuery *> *)expansionsIn:(ORMModel *)model notes:(NSMutableArray<NSString *> *)notes depth:(NSUInteger)depth kept:(NSSet<NSString *> *)kept
{
	for (ORMQueryPart *step in [self.root tree]) {
		ORMFactType *fact = step.isStep && ![kept containsObject:step.identifier] ? [model elementWithId:step.ref] : nil;
		if (![fact isKindOfClass:[ORMFactType class]] || !fact.isDerived || [fact derivationRule].isStored) {
			continue;
		}
		NSString *unplain = nil;
		ORMStoredQuery *rule = [fact derivationQueryIn:model whyNot:&unplain];
		NSArray *rules = rule != nil ? [rule alternativeRulesFor:fact] : nil;
		if (rules == nil || ![step splitsThrough:fact]) {
			continue;
		}
		if (depth > 16) {
			[notes addObject:[NSString stringWithFormat:@"\"%@\" is derived through itself, which queries do not run.",
			                                            [fact displayText]]];
			return nil;
		}
		NSMutableArray *expansions = [NSMutableArray array];
		if ([fact derivationRule].isPartial) {
			NSArray *entered = [self expansionsIn:model notes:notes depth:depth + 1 kept:[kept setByAddingObject:step.identifier]];
			if (entered == nil) {
				return nil;
			}
			[expansions addObjectsFromArray:entered];
		}
		for (NSUInteger i = 0; i < [rules count]; i++) {
			ORMStoredQuery *one = [self copy];
			ORMQueryPart *at = nil;
			for (ORMQueryPart *each in [one.root tree]) {
				at = [each.identifier isEqualToString:step.identifier] ? each : at;
			}
			ORMStoredQuery *alternative = [rules objectAtIndex:i];
			NSString *why = [at expandThrough:fact derivation:[ORMQuery queryOf:alternative model:model] rule:alternative round:1000 * (depth + 1) + i model:model];
			if (why != nil) {
				[notes addObject:why];
				return nil;
			}
			NSArray *theirs = [one expansionsIn:model notes:notes depth:depth + 1 kept:kept];
			if (theirs == nil) {
				return nil;
			}
			[expansions addObjectsFromArray:theirs];
		}
		return expansions;
	}
	ORMStoredQuery *expanded = [ORMQuery expansionOf:self model:model notes:notes kept:kept];
	return expanded != nil ? @[ expanded ] : nil;
}

@end

@implementation ORMQueryExpression (ORMQuery)

/* An expression as a term: a node's variable, a constant, a function. */
- (ORMTerm *)termWith:(NSDictionary *)variables
{
	switch (self.kind) {
	case ORMQueryExpressionNode: {
		ORMVariable *variable = [variables objectForKey:self.nodeId ?: @""];
		return variable != nil ? [ORMTerm termWithVariable:variable] : [ORMTerm termWithConstant:@"?"];
	}
	case ORMQueryExpressionConstant:
		return [ORMTerm termWithConstant:self.constant ?: @""];
	case ORMQueryExpressionAggregate: {
		/* As a step's aggregate is said: "the maximum of Moment2 for that
		 * FillUp1". */
		NSDictionary *functions = @{ @"count": @"count", @"total": @"total", @"avg": @"average", @"max": @"maximum",
			                         @"min": @"minimum" };
		/* For several, "for that Vehicle and Month". */
		NSMutableArray *groups = [NSMutableArray array];
		for (NSString *groupId in self.groups) {
			ORMVariable *group = [variables objectForKey:groupId];
			if (group != nil) {
				[groups addObject:[ORMTerm termWithVariable:group]];
			}
		}
		ORMTerm *group = [groups count] > 1 ? [ORMTerm termWithFunction:@"groups" arguments:groups aggregate:NO]
		                                    : [groups firstObject];
		return [ORMTerm termWithFunction:[functions objectForKey:self.function] ?: self.function
		                       arguments:@[ [[self.arguments firstObject] termWith:variables] ]
		                       aggregate:YES
		                           group:group];
	}
	case ORMQueryExpressionFunction:
		break;
	}
	NSMutableArray *arguments = [NSMutableArray array];
	for (ORMQueryExpression *argument in self.arguments) {
		[arguments addObject:[argument termWith:variables]];
	}
	return [ORMTerm termWithFunction:self.function arguments:arguments aggregate:NO];
}

/* What kind of value the expression gives: N a number, T a moment or a
 * date, ? another (text, a truth value, an object), by the kinds of the
 * nodes given (by id). A quoted constant is text, or a date where one is
 * wanted. */
- (unichar)kindWithNumeric:(NSSet *)numeric temporal:(NSSet *)temporal
{
	switch (self.kind) {
	case ORMQueryExpressionNode:
		return [numeric containsObject:self.nodeId ?: @""] ? 'N'
			: [temporal containsObject:self.nodeId ?: @""] ? 'T' : '?';
	case ORMQueryExpressionConstant:
		return [self.constant hasPrefix:@"'"] ? '?' : 'N';
	case ORMQueryExpressionAggregate:
		return [@[ @"max", @"min" ] containsObject:self.function]
			? [[self.arguments firstObject] kindWithNumeric:numeric temporal:temporal] : 'N';
	case ORMQueryExpressionFunction: {
		NSString *kinds = [[ORMQueryExpression functionKinds] objectForKey:self.function ?: @""];
		unichar result = [kinds length] > 0 ? [kinds characterAtIndex:[kinds length] - 1] : '?';
		return result == '*' ? [[self.arguments firstObject] kindWithNumeric:numeric temporal:temporal] : result;
	}
	}
	return '?';
}

/* What a function does not take, in the expression: an argument of
 * another kind than it wants, and the kind (N or T) in *wanted; nil where
 * each is of the kind wanted. */
- (ORMQueryExpression *)wrongKindWithNumeric:(NSSet *)numeric temporal:(NSSet *)temporal wanted:(unichar *)wanted
{
	if (self.kind != ORMQueryExpressionFunction) {
		return nil;
	}
	NSString *kinds = [[ORMQueryExpression functionKinds] objectForKey:self.function ?: @""];
	for (NSUInteger i = 0; i < [self.arguments count]; i++) {
		ORMQueryExpression *argument = [self.arguments objectAtIndex:i];
		ORMQueryExpression *inner = [argument wrongKindWithNumeric:numeric temporal:temporal wanted:wanted];
		if (inner != nil) {
			return inner;
		}
		unichar want = i < [kinds length] ? [kinds characterAtIndex:i] : '*';
		unichar have = [argument kindWithNumeric:numeric temporal:temporal];
		BOOL dateText = want == 'T' && argument.kind == ORMQueryExpressionConstant && have == '?';
		if (want != '*' && want != have && !dateText) {
			*wanted = want;
			return argument;
		}
	}
	return nil;
}

/* Why an aggregate cannot be the value node's, under the node: each node
 * it is for that node or above it, what it aggregates below them, a total
 * or an average of numbers, a count of a type given; nil where it can. */
- (NSString *)refusalAsAggregateUnder:(ORMQueryNode *)under byId:(NSDictionary *)byId numeric:(NSSet *)numeric given:(ORMObjectType *)given
{
	ORMQueryNode *of = [byId objectForKey:[[self.arguments firstObject] nodeId] ?: @""];
	/* Grouped by the first node it is for that is not computed: the node
	 * it is under or one above, over what it aggregates. The others it is
	 * also for may be any before it ("for Vehicle, Month, Currency"). */
	ORMQueryNode *grouped = nil;
	for (NSString *groupId in self.groups) {
		ORMQueryNode *group = [byId objectForKey:groupId];
		if (group != nil && !group.isValue) {
			grouped = group;
			break;
		}
	}
	if (grouped == nil) {
		return @"An aggregate is for a node a step reaches, or the root, besides any value nodes.";
	}
	if (![grouped isAtOrAbove:under]) {
		return [NSString stringWithFormat:@"An aggregate is for the node it is under, or one above: %@ is not.",
		                                  [grouped designation]];
	}
	if (of == nil || of == grouped || ![grouped isAtOrAbove:of]) {
		return [NSString stringWithFormat:@"An aggregate for %@ is of a node below it.", [grouped designation]];
	}
	if ([@[ @"total", @"avg" ] containsObject:self.function] && ![numeric containsObject:of.identifier ?: @""]) {
		return [NSString stringWithFormat:@"A total or an average is of numbers; %@ is not one.", [of designation]];
	}
	if ([self.function isEqualToString:@"count"] && given == nil) {
		return @"A count is a number: name the value type it is of.";
	}
	return nil;
}

@end
