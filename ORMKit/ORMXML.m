/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMXML.h"

NSString * const ORMRootNamespace = @"http://schemas.neumont.edu/ORM/2006-04/ORMRoot";
NSString * const ORMCoreNamespace = @"http://schemas.neumont.edu/ORM/2006-04/ORMCore";
NSString * const ORMDiagramNamespace = @"http://schemas.neumont.edu/ORM/2006-04/ORMDiagram";
NSString * const ORMDiagramDisplayNamespace = @"http://schemas.neumont.edu/ORM/2008-11/DiagramDisplay";
NSString * const ORMCoreDataNamespace = @"http://schemas.ormkit.org/2026-10/CoreDataBridge";
NSString * const ORMQueryNamespace = @"http://schemas.ormkit.org/2026-10/Queries";
NSString * const ORMValuesNamespace = @"http://schemas.ormkit.org/2026-10/Values";

NSArray<NSString *> *
ORMKitNamespaces(void)
{
	return @[ ORMCoreDataNamespace, ORMQueryNamespace, ORMValuesNamespace ];
}

const double ORMPointsPerInch = 72.0;

static void ORMCopyLayout(NSXMLDocument *from, NSXMLDocument *to);

NSArray<NSString *> *
ORMGeneratedNamespaces(void)
{
	return @[ @"http://schemas.neumont.edu/ORM/Abstraction/2007-06/Core",
	          @"http://schemas.neumont.edu/ORM/Abstraction/2007-06/DataTypes/Core",
	          @"http://schemas.neumont.edu/ORM/Relational/2007-06/ConceptualDatabase",
	          @"http://schemas.neumont.edu/ORM/Bridge/2007-06/ORMToORMAbstraction",
	          @"http://schemas.neumont.edu/ORM/Bridge/2007-06/ORMAbstractionToConceptualDatabase",
	          @"http://schemas.neumont.edu/ORM/2007-11/RelationalView" ];
}

#pragma mark Reading

NSCharacterSet *
ORMNonAlphanumericCharacters(void)
{
	static NSCharacterSet *set;
	@synchronized([NSCharacterSet class]) {
		if (set == nil) {
			set = [[NSCharacterSet alphanumericCharacterSet] invertedSet];
		}
		return set;
	}
}

NSCharacterSet *
ORMNonWhitespaceCharacters(void)
{
	static NSCharacterSet *set;
	@synchronized([NSCharacterSet class]) {
		if (set == nil) {
			set = [[NSCharacterSet whitespaceCharacterSet] invertedSet];
		}
		return set;
	}
}

NSCharacterSet *
ORMNonLetterCharacters(void)
{
	static NSCharacterSet *set;
	@synchronized([NSCharacterSet class]) {
		if (set == nil) {
			set = [[NSCharacterSet letterCharacterSet] invertedSet];
		}
		return set;
	}
}

BOOL
ORMIsWhitespace(unichar c)
{
	return (c >= 0x09 && c <= 0x0D) || c == ' ' || c == 0x85 || c == 0xA0 || c == 0x1680 || (c >= 0x2000 && c <= 0x200A)
	       || c == 0x2028 || c == 0x2029 || c == 0x202F || c == 0x205F || c == 0x3000;
}

BOOL
ORMIs(NSXMLNode *node, NSString *uri, NSString *local)
{
	/* The name first: it tells most elements apart, and on GNUstep each
	 * of -localName and -URI makes a new string of libxml2's. */
	return [node kind] == NSXMLElementKind && (local == nil || [[node localName] isEqualToString:local])
		&& [[node URI] isEqualToString:uri];
}

/* The element's first child, then each one's next: what -children lists,
 * without the array GNUstep makes for each call. */
static NSXMLNode *
ORMFirstChild(NSXMLNode *element)
{
	return [element childCount] > 0 ? [element childAtIndex:0] : nil;
}

NSArray<NSXMLElement *> *
ORMChildren(NSXMLElement *element, NSString *uri, NSString *local)
{
	NSMutableArray *found = [NSMutableArray array];
	for (NSXMLNode *child = ORMFirstChild(element); child != nil; child = [child nextSibling]) {
		if (ORMIs(child, uri, local)) {
			[found addObject:child];
		}
	}
	return found;
}

NSXMLElement *
ORMChild(NSXMLElement *element, NSString *uri, NSString *local)
{
	for (NSXMLNode *child = ORMFirstChild(element); child != nil; child = [child nextSibling]) {
		if (ORMIs(child, uri, local)) {
			return (NSXMLElement *)child;
		}
	}
	return nil;
}

NSArray<NSXMLElement *> *
ORMGrandchildren(NSXMLElement *element, NSString *uri, NSString *local, NSString *childURI, NSString *childLocal)
{
	NSMutableArray *found = [NSMutableArray array];
	for (NSXMLElement *child in ORMChildren(element, uri, local)) {
		[found addObjectsFromArray:ORMChildren(child, childURI, childLocal)];
	}
	return found;
}

static void
ORMCollect(NSXMLElement *element, NSString *uri, NSString *local, NSMutableArray *found)
{
	for (NSXMLNode *child = ORMFirstChild(element); child != nil; child = [child nextSibling]) {
		if ([child kind] != NSXMLElementKind) {
			continue;
		}
		if (ORMIs(child, uri, local)) {
			[found addObject:child];
		}
		ORMCollect((NSXMLElement *)child, uri, local, found);
	}
}

NSArray<NSXMLElement *> *
ORMDescendants(NSXMLElement *element, NSString *uri, NSString *local)
{
	NSMutableArray *found = [NSMutableArray array];
	ORMCollect(element, uri, local, found);
	return found;
}

NSString *
ORMAttribute(NSXMLElement *element, NSString *name)
{
	return [[element attributeForName:name] stringValue];
}

static void ORMWillRemoveAttribute(NSXMLElement *element, NSString *name);
static NSUInteger ORMPlaceOfAttribute(NSXMLElement *element, NSString *name);

void
ORMSetAttribute(NSXMLElement *element, NSString *name, NSString *value)
{
	NSXMLNode *attribute = [element attributeForName:name];
	if (value == nil) {
		if (attribute != nil) {
			ORMWillRemoveAttribute(element, name);
			[element removeAttributeForName:name];
		}
		return;
	}
	if (attribute != nil) {
		if (![[attribute stringValue] isEqualToString:value]) {
			[attribute setStringValue:value];
		}
		return;
	}
	NSXMLNode *added = [NSXMLNode attributeWithName:name stringValue:value];
	NSUInteger index = ORMPlaceOfAttribute(element, name);
	if (index == NSNotFound) {
		[element addAttribute:added];
		return;
	}
	/* Back where it was taken from. */
	NSMutableArray *attributes = [NSMutableArray array];
	for (NSXMLNode *each in [element attributes]) {
		[attributes addObject:[each copy]];
	}
	[attributes insertObject:added atIndex:index];
	for (NSXMLNode *each in [[element attributes] copy]) {
		[element removeAttributeForName:[each name]];
	}
	for (NSXMLNode *each in attributes) {
		[element addAttribute:each];
	}
}

BOOL
ORMBoolAttribute(NSXMLElement *element, NSString *name, BOOL fallback)
{
	NSString *value = ORMAttribute(element, name);
	if (value == nil) {
		return fallback;
	}
	return [value caseInsensitiveCompare:@"true"] == NSOrderedSame || [value isEqualToString:@"1"];
}

void
ORMSetBoolAttribute(NSXMLElement *element, NSString *name, BOOL value, BOOL fallback)
{
	ORMSetAttribute(element, name, value == fallback ? nil : (value ? @"true" : @"false"));
}

NSString *
ORMRef(NSXMLElement *element)
{
	return ORMAttribute(element, @"ref");
}

#pragma mark Making

/* The prefix NORMA gives a namespace. */
static NSString *
ORMUsualPrefix(NSString *uri)
{
	NSDictionary *prefixes = @{ ORMRootNamespace: @"ormRoot", ORMCoreNamespace: @"orm",
	                            ORMDiagramNamespace: @"ormDiagram", ORMDiagramDisplayNamespace: @"diagramDisplay",
	                            ORMCoreDataNamespace: @"ormcd", ORMQueryNamespace: @"ormq",
	                            ORMValuesNamespace: @"ormv" };
	return [prefixes objectForKey:uri] ?: @"ns";
}

/* The prefix the root gives the namespace; with declare, the usual one,
 * declared there, when it gives none. */
static void ORMDeclared(NSXMLDocument *document, NSString *prefix);
static void ORMMade(NSXMLElement *container);
static NSXMLElement *ORMPutBackContainer(NSXMLElement *parent, NSString *uri, NSString *local);

static NSString *
ORMPrefix(NSXMLDocument *document, NSString *uri, BOOL declare)
{
	NSXMLElement *root = [document rootElement];
	for (NSXMLNode *namespace in [root namespaces]) {
		if ([[namespace stringValue] isEqualToString:uri]) {
			return [namespace name] ?: @"";
		}
	}
	if (!declare) {
		return nil;
	}
	NSString *prefix = ORMUsualPrefix(uri);
	[root addNamespace:[NSXMLNode namespaceWithName:prefix stringValue:uri]];
	ORMDeclared(document, prefix);
	return prefix;
}

static NSString *
ORMQualify(NSString *prefix, NSString *local)
{
	return [prefix length] > 0 ? [NSString stringWithFormat:@"%@:%@", prefix, local] : local;
}

NSXMLElement *
ORMNewElement(NSXMLDocument *document, NSString *uri, NSString *local)
{
	return [[NSXMLElement alloc] initWithName:ORMQualify(ORMPrefix(document, uri, YES), local) URI:uri];
}

NSXMLElement *
ORMNewElementWithId(NSXMLDocument *document, NSString *uri, NSString *local, NSString *elementId)
{
	NSXMLElement *element = ORMNewElement(document, uri, local);
	ORMSetAttribute(element, @"id", elementId ?: ORMNewId());
	return element;
}

NSXMLElement *
ORMNewRef(NSXMLDocument *document, NSString *uri, NSString *local, NSString *target)
{
	NSXMLElement *element = ORMNewElement(document, uri, local);
	ORMSetAttribute(element, @"ref", target);
	return element;
}

/* Where a child goes among its siblings, by NORMA's schema: the order
 * NORMA writes them in. Unknown children keep their place after the
 * known ones. */
static NSInteger
ORMRank(NSString *local)
{
	static NSDictionary *ranks;
	if (ranks == nil) {
		NSArray *order = @[
			/* An ORMModel's sections. */
			@"Objects", @"Facts", @"Constraints", @"DataTypes", @"Functions", @"CustomReferenceModes", @"ModelNotes",
			@"ModelErrors", @"ReferenceModeKinds", @"RecognizedPhrases", @"Extensions",
			/* An object type's. */
			@"Definitions", @"Notes", @"Abbreviations", @"CardinalityRestriction", @"PlayedRoles",
			@"SubtypeDerivationRule", @"PreferredIdentifier",
			@"NestedPredicate", @"ConceptualDataType", @"ValueRestriction", @"Instances",
			/* A fact type's. */
			@"FactRoles", @"ReadingOrders", @"InternalConstraints", @"DerivationRule",
			/* A role's. */
			@"RolePlayer",
			/* A shape's. */
			@"RelativeShapes", @"Subject", @"RoleDisplayOrder",
		];
		NSMutableDictionary *built = [NSMutableDictionary dictionary];
		[order enumerateObjectsUsingBlock:^(NSString *name, NSUInteger i, BOOL *stop) {
			if ([built objectForKey:name] == nil) {
				[built setObject:@(i) forKey:name];
			}
		}];
		ranks = built;
	}
	NSNumber *rank = [ranks objectForKey:local];
	return rank != nil ? [rank integerValue] : NSIntegerMax;
}

/* The rank among the parent's children: a fact type's Instances come last,
 * after its DerivationRule, where an object type's come before what is a
 * fact type's. */
static NSInteger
ORMRankIn(NSXMLElement *parent, NSString *local)
{
	if ([local isEqualToString:@"Instances"] && [[parent localName] hasSuffix:@"Fact"]) {
		return ORMRank(@"DerivationRule") + 1;
	}
	return ORMRank(local);
}

void
ORMInsertChild(NSXMLElement *parent, NSXMLElement *child)
{
	NSInteger rank = ORMRankIn(parent, [child localName]);
	NSArray *children = [parent children];
	NSUInteger index = [children count];
	if (rank != NSIntegerMax) {
		for (NSUInteger i = 0; i < [children count]; i++) {
			NSXMLNode *sibling = [children objectAtIndex:i];
			if ([sibling kind] == NSXMLElementKind && ORMRankIn(parent, [sibling localName]) > rank) {
				index = i;
				break;
			}
		}
	}
	[parent insertChild:child atIndex:index];
}

NSXMLElement *
ORMEnsureChild(NSXMLDocument *document, NSXMLElement *parent, NSString *uri, NSString *local)
{
	NSXMLElement *child = ORMChild(parent, uri, local);
	if (child != nil) {
		return child;
	}
	/* One taken out when it was left empty, back: what was in it comes
	 * back to it. */
	child = ORMPutBackContainer(parent, uri, local);
	if (child != nil) {
		return child;
	}
	child = ORMNewElement(document, uri, local);
	ORMInsertChild(parent, child);
	ORMMade(child);
	return child;
}

NSString *
ORMChildText(NSXMLElement *parent, NSString *uri, NSString *local)
{
	NSXMLElement *child = ORMChild(parent, uri, local);
	return child != nil ? [child stringValue] : nil;
}

NSXMLElement *
ORMSetChildText(NSXMLDocument *document, NSXMLElement *parent, NSString *uri, NSString *local, NSString *text)
{
	if ([text length] == 0) {
		ORMDetach(ORMChild(parent, uri, local));
		return nil;
	}
	NSXMLElement *child = ORMEnsureChild(document, parent, uri, local);
	if (![[child stringValue] isEqualToString:text]) {
		ORMSetText(child, text);
	}
	return child;
}

void
ORMPruneIfEmpty(NSXMLElement *element)
{
	for (NSXMLNode *child in [element children]) {
		if ([child kind] == NSXMLElementKind) {
			return;
		}
	}
	ORMDetach(element);
}

#pragma mark Identifiers

NSString *
ORMNewId(void)
{
	NSMutableDictionary *thread = [[NSThread currentThread] threadDictionary];
	NSString *prefix = [thread objectForKey:@"ORMIdPrefix"];
	if (prefix != nil) {
		NSUInteger count = [[thread objectForKey:@"ORMIdCount"] unsignedIntegerValue] + 1;
		[thread setObject:@(count) forKey:@"ORMIdCount"];
		return [NSString stringWithFormat:@"_%@.%lu", prefix, (unsigned long)count];
	}
	return [@"_" stringByAppendingString:[[[NSUUID UUID] UUIDString] uppercaseString]];
}

/* FNV-1a over the bytes, from the offset basis given. */
static uint64_t
ORMHash64(const unsigned char *bytes, NSUInteger length, uint64_t hash)
{
	for (NSUInteger i = 0; i < length; i++) {
		hash ^= bytes[i];
		hash *= 0x100000001B3ULL;
	}
	return hash;
}

NSString *
ORMStableId(NSString *seed)
{
	NSData *data = [seed dataUsingEncoding:NSUTF8StringEncoding];
	uint64_t high = ORMHash64([data bytes], [data length], 0xCBF29CE484222325ULL);
	uint64_t low = ORMHash64([data bytes], [data length], 0x84222325CBF29CE4ULL);
	return [NSString stringWithFormat:@"_%08X-%04X-%04X-%04X-%012llX", (unsigned)(high >> 32),
	                                  (unsigned)((high >> 16) & 0xFFFF), (unsigned)(high & 0xFFFF),
	                                  (unsigned)(low >> 48), (unsigned long long)(low & 0xFFFFFFFFFFFFULL)];
}

void
ORMBeginIds(NSString *prefix)
{
	NSMutableDictionary *thread = [[NSThread currentThread] threadDictionary];
	[thread setObject:prefix forKey:@"ORMIdPrefix"];
	[thread setObject:@0 forKey:@"ORMIdCount"];
}

void
ORMEndIds(void)
{
	NSMutableDictionary *thread = [[NSThread currentThread] threadDictionary];
	[thread removeObjectForKey:@"ORMIdPrefix"];
	[thread removeObjectForKey:@"ORMIdCount"];
}

NSXMLElement *
ORMElementWithId(NSXMLDocument *document, NSString *elementId)
{
	if (elementId == nil) {
		return nil;
	}
	NSMutableArray *pending = [NSMutableArray arrayWithObject:[document rootElement]];
	while ([pending count] > 0) {
		NSXMLElement *element = [pending lastObject];
		[pending removeLastObject];
		if ([ORMAttribute(element, @"id") isEqualToString:elementId]) {
			return element;
		}
		for (NSXMLNode *child = ORMFirstChild(element); child != nil; child = [child nextSibling]) {
			if ([child kind] == NSXMLElementKind) {
				[pending addObject:child];
			}
		}
	}
	return nil;
}

NSDictionary<NSString *, NSXMLElement *> *
ORMIndexIds(NSXMLDocument *document)
{
	NSMutableDictionary *index = [NSMutableDictionary dictionary];
	NSMutableArray *pending = [NSMutableArray arrayWithObject:[document rootElement]];
	while ([pending count] > 0) {
		NSXMLElement *element = [pending lastObject];
		[pending removeLastObject];
		NSString *elementId = ORMAttribute(element, @"id");
		if (elementId != nil) {
			[index setObject:element forKey:elementId];
		}
		for (NSXMLNode *child = ORMFirstChild(element); child != nil; child = [child nextSibling]) {
			if ([child kind] == NSXMLElementKind) {
				[pending addObject:child];
			}
		}
	}
	return index;
}

NSXMLDocument *
ORMCopyDocument(NSXMLDocument *document)
{
#if defined(__APPLE__)
	NSXMLDocument *copy = [document copy];
#else
	/* gnustep-base's -[NSXMLDocument copyWithZone:] gives the copy a URI
	 * without its terminating NUL, and copying that copy reads past it
	 * (AddressSanitizer: heap-buffer-overflow in xmlCopyDoc), so the root
	 * is copied into a new document instead. */
	NSXMLDocument *copy = [[NSXMLDocument alloc] initWithRootElement:[[document rootElement] copy]];
	[copy setVersion:[document version] ?: @"1.0"];
	[copy setCharacterEncoding:[document characterEncoding] ?: @"utf-8"];
#endif
	if ([copy isStandalone] != [document isStandalone]) {
		[copy setStandalone:[document isStandalone]];
	}
	if ([document version] != nil && ![[copy version] isEqualToString:[document version]]) {
		[copy setVersion:[document version]];
	}
	if ([document characterEncoding] != nil
	    && ![[copy characterEncoding] isEqualToString:[document characterEncoding]]) {
		[copy setCharacterEncoding:[document characterEncoding]];
	}
	ORMCopyLayout(document, copy);
	return copy;
}

#pragma mark Geometry

NSRect
ORMParseBounds(NSString *text)
{
	NSArray *parts = [text componentsSeparatedByString:@","];
	if ([parts count] != 4) {
		return NSZeroRect;
	}
	double v[4];
	for (NSUInteger i = 0; i < 4; i++) {
		v[i] = [[[parts objectAtIndex:i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
			doubleValue] * ORMPointsPerInch;
	}
	return NSMakeRect(v[0], v[1], v[2], v[3]);
}

/* As .NET writes a double: the shortest form that reads back the same. */
static NSString *
ORMFormatInches(double points)
{
	double inches = points / ORMPointsPerInch;
	for (int digits = 1; digits <= 17; digits++) {
		NSString *text = [NSString stringWithFormat:@"%.*g", digits, inches];
		if ([text doubleValue] == inches) {
			return text;
		}
	}
	return [NSString stringWithFormat:@"%.17g", inches];
}

NSString *
ORMFormatBounds(NSRect bounds)
{
	return [NSString stringWithFormat:@"%@, %@, %@, %@", ORMFormatInches(NSMinX(bounds)),
	        ORMFormatInches(NSMinY(bounds)), ORMFormatInches(NSWidth(bounds)), ORMFormatInches(NSHeight(bounds))];
}

NSPoint
ORMParsePoint(NSString *text)
{
	NSArray *parts = [text componentsSeparatedByString:@","];
	if ([parts count] != 2) {
		return NSZeroPoint;
	}
	return NSMakePoint([[parts objectAtIndex:0] doubleValue] * ORMPointsPerInch,
	                   [[parts objectAtIndex:1] doubleValue] * ORMPointsPerInch);
}

NSString *
ORMFormatPoint(NSPoint point)
{
	return [NSString stringWithFormat:@"%@, %@", ORMFormatInches(point.x), ORMFormatInches(point.y)];
}

#pragma mark Serializing

/* Text's newlines are written as the file's: parsing turned NORMA's
 * CRLF in a note into LF, and .NET writes it back as CRLF. */
static void
ORMEscape(NSMutableString *out, NSString *text, BOOL attribute, NSString *newline)
{
	NSUInteger length = [text length];
	NSUInteger start = 0;
	for (NSUInteger i = 0; i < length; i++) {
		unichar c = [text characterAtIndex:i];
		NSString *entity = nil;
		switch (c) {
		case '&': entity = @"&amp;"; break;
		case '<': entity = @"&lt;"; break;
		case '>': entity = @"&gt;"; break;
		case '"': entity = attribute ? @"&quot;" : nil; break;
		case '\r': entity = @"&#xD;"; break;
		case '\n': entity = attribute ? @"&#xA;" : ([newline isEqualToString:@"\n"] ? nil : newline); break;
		case '\t': entity = attribute ? @"&#x9;" : nil; break;
		default: break;
		}
		if (entity != nil) {
			if (i > start) {
				[out appendString:[text substringWithRange:NSMakeRange(start, i - start)]];
			}
			[out appendString:entity];
			start = i + 1;
		}
	}
	if (length > start) {
		[out appendString:[text substringFromIndex:start]];
	}
}

/* Whether the element holds elements: then it is laid out a child a line,
 * and the whitespace between them is the writer's, not the content's. */
static BOOL
ORMHasElementChildren(NSXMLElement *element)
{
	for (NSXMLNode *child = ORMFirstChild(element); child != nil; child = [child nextSibling]) {
		if ([child kind] == NSXMLElementKind) {
			return YES;
		}
	}
	return NO;
}

static void
ORMWriteNamespaces(NSMutableString *out, NSXMLElement *element)
{
	/* Below the root, only what the root does not already declare:
	 * gnustep-base gives an element made apart from the document a
	 * declaration of its own namespace, which the file need not repeat. */
	NSXMLElement *root = [[element rootDocument] rootElement];
	for (NSXMLNode *namespace in [element namespaces]) {
		NSString *prefix = [namespace name];
		if (root != nil && element != root) {
			BOOL declared = NO;
			for (NSXMLNode *rootNamespace in [root namespaces]) {
				if ([([rootNamespace name] ?: @"") isEqualToString:(prefix ?: @"")]
				    && [[rootNamespace stringValue] isEqualToString:[namespace stringValue]]) {
					declared = YES;
				}
			}
			if (declared) {
				continue;
			}
		}
		[out appendString:[prefix length] > 0 ? [NSString stringWithFormat:@" xmlns:%@=\"", prefix] : @" xmlns=\""];
		ORMEscape(out, [namespace stringValue], YES, nil);
		[out appendString:@"\""];
	}
}

static void
ORMWriteElement(NSMutableString *out, NSXMLElement *element, NSUInteger depth, NSString *indent, NSString *newline,
                BOOL attributesFirst)
{
	for (NSUInteger i = 0; i < depth; i++) {
		[out appendString:indent];
	}
	[out appendFormat:@"<%@", [element name]];
	if (!attributesFirst) {
		ORMWriteNamespaces(out, element);
	}
	for (NSXMLNode *attribute in [element attributes]) {
		NSString *name = [attribute name];
		/* GNUstep names a parsed attribute without its prefix; put it
		 * back from the attribute's namespace. */
		if ([[attribute URI] length] > 0 && [name rangeOfString:@":"].location == NSNotFound) {
			NSString *prefix = nil;
			for (NSXMLNode *namespace in [[[element rootDocument] rootElement] namespaces]) {
				if ([[namespace stringValue] isEqualToString:[attribute URI]]) {
					prefix = [namespace name];
				}
			}
			if ([[attribute URI] isEqualToString:@"http://www.w3.org/XML/1998/namespace"]) {
				prefix = @"xml";
			}
			name = ORMQualify(prefix, name);
		}
		[out appendFormat:@" %@=\"", name];
		ORMEscape(out, [attribute stringValue], YES, nil);
		[out appendString:@"\""];
	}
	if (attributesFirst) {
		ORMWriteNamespaces(out, element);
	}
	NSArray *children = [element children];
	if ([children count] == 0) {
		[out appendString:@" />"];
		[out appendString:newline];
		return;
	}
	if (!ORMHasElementChildren(element)) {
		[out appendString:@">"];
		for (NSXMLNode *child in children) {
			if ([child kind] == NSXMLTextKind) {
				ORMEscape(out, [child stringValue], NO, newline);
			} else {
				[out appendString:[child XMLString]];
			}
		}
		[out appendFormat:@"</%@>", [element name]];
		[out appendString:newline];
		return;
	}
	[out appendString:@">"];
	[out appendString:newline];
	for (NSXMLNode *child in children) {
		if ([child kind] == NSXMLElementKind) {
			ORMWriteElement(out, (NSXMLElement *)child, depth + 1, indent, newline, NO);
		} else if ([child kind] == NSXMLTextKind) {
			NSString *text = [[child stringValue]
				stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
			if ([text length] > 0) {
				for (NSUInteger i = 0; i <= depth; i++) {
					[out appendString:indent];
				}
				ORMEscape(out, text, NO, newline);
				[out appendString:newline];
			}
		} else if ([child kind] == NSXMLCommentKind) {
			for (NSUInteger i = 0; i <= depth; i++) {
				[out appendString:indent];
			}
			[out appendString:[child XMLString]];
			[out appendString:newline];
		}
	}
	for (NSUInteger i = 0; i < depth; i++) {
		[out appendString:indent];
	}
	[out appendFormat:@"</%@>", [element name]];
	[out appendString:newline];
}

/* The layout the bytes were written in: a byte-order mark, CRLF or LF,
 * and what one level of indentation is. */
static NSDictionary *
ORMLayoutOfData(NSData *data)
{
	const unsigned char *bytes = [data bytes];
	NSUInteger length = [data length];
	BOOL bom = length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF;
	BOOL crlf = NO;
	NSString *indent = @"\t";
	for (NSUInteger i = 0; i < length; i++) {
		if (bytes[i] == '\n') {
			crlf = i > 0 && bytes[i - 1] == '\r';
			/* The indentation of the first indented line after the root. */
			for (NSUInteger j = i + 1; j < length && bytes[j] != '<'; j++) {
				if (bytes[j] == '\n') {
					i = j;
					continue;
				}
				if (bytes[j] == ' ') {
					NSUInteger k = j;
					while (k < length && bytes[k] == ' ') {
						k++;
					}
					indent = [@"" stringByPaddingToLength:k - j withString:@" " startingAtIndex:0];
				} else if (bytes[j] != '\t' && bytes[j] != '\r') {
					indent = @"";
				}
				break;
			}
			break;
		}
	}
	/* Whether the root's start tag gives its attributes before its xmlns
	 * declarations: NSXML keeps the two apart. */
	BOOL attributesFirst = NO;
	NSString *head = [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(0, MIN(length, (NSUInteger)8192))]
	                                        encoding:NSUTF8StringEncoding];
	NSRange root = [head rangeOfString:@"<" options:0 range:NSMakeRange(1, [head length] > 1 ? [head length] - 1 : 0)];
	while (root.location != NSNotFound && root.location + 1 < [head length]
	       && ([head characterAtIndex:root.location + 1] == '?' || [head characterAtIndex:root.location + 1] == '!')) {
		root = [head rangeOfString:@"<" options:0 range:NSMakeRange(root.location + 1, [head length] - root.location - 1)];
	}
	if (root.location != NSNotFound) {
		NSRange space = [head rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet] options:0
		                                        range:NSMakeRange(root.location, [head length] - root.location)];
		if (space.location != NSNotFound) {
			NSScanner *scanner = [NSScanner scannerWithString:[head substringFromIndex:space.location]];
			NSString *firstName = nil;
			[scanner scanUpToString:@"=" intoString:&firstName];
			firstName = [firstName stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
			attributesFirst = [firstName length] > 0 && ![firstName hasPrefix:@"xmlns"];
		}
	}
	/* What comes before the root element (the XML declaration or not, a
	 * blank line) and after it, as the file has them. */
	NSUInteger start = bom ? 3 : 0;
	NSUInteger rootAt = start;
	while (rootAt + 1 < length && !(bytes[rootAt] == '<' && bytes[rootAt + 1] != '?' && bytes[rootAt + 1] != '!')) {
		rootAt++;
	}
	NSString *prolog = [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(start, rootAt - start)]
	                                         encoding:NSUTF8StringEncoding] ?: @"";
	NSUInteger end = length;
	while (end > 0 && bytes[end - 1] != '>') {
		end--;
	}
	NSString *trailer = [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(end, length - end)]
	                                          encoding:NSUTF8StringEncoding] ?: @"";
	return @{ @"bom": @(bom), @"newline": crlf ? @"\r\n" : @"\n", @"indent": indent,
	          @"attributesFirst": @(attributesFirst), @"prolog": prolog, @"trailer": trailer };
}

/* How the file a document came from was laid out, by its root, so it
 * goes back the same way; a new document is laid out as NORMA does it. */
static NSMapTable *
ORMLayouts(void)
{
	static NSMapTable *layouts;
	if (layouts == nil) {
		layouts = [NSMapTable weakToStrongObjectsMapTable];
	}
	return layouts;
}

NSXMLDocument *
ORMParseDocument(NSData *data, NSString **reason)
{
	/* No data at all (a file that could not be read) is said so, rather
	 * than handed to NSXMLDocument, which raises on nil. */
	if (data == nil) {
		if (reason != NULL) {
			*reason = @"Nothing was read.";
		}
		return nil;
	}
	NSError *error = nil;
	NSXMLDocument *document = [[NSXMLDocument alloc] initWithData:data options:0 error:&error];
	if (document == nil || [document rootElement] == nil) {
		if (reason != NULL) {
			*reason = [error localizedDescription] ?: @"The file is not XML.";
		}
		return nil;
	}
	@synchronized (ORMLayouts()) {
		[ORMLayouts() setObject:ORMLayoutOfData(data) forKey:[document rootElement]];
	}
	return document;
}

NSData *
ORMDataOfDocument(NSXMLDocument *document)
{
	NSDictionary *layout = nil;
	@synchronized (ORMLayouts()) {
		layout = [ORMLayouts() objectForKey:[document rootElement]];
	}
	if (layout == nil) {
		layout = @{ @"bom": @YES, @"newline": @"\r\n", @"indent": @"\t" };
	}
	NSString *newline = [layout objectForKey:@"newline"];
	NSMutableString *out = [NSMutableString string];
	NSString *prolog = [layout objectForKey:@"prolog"];
	if (prolog != nil) {
		[out appendString:prolog];
	} else {
		[out appendFormat:@"<?xml version=\"%@\" encoding=\"utf-8\"?>", [document version] ?: @"1.0"];
		[out appendString:newline];
	}
	ORMWriteElement(out, [document rootElement], 0, [layout objectForKey:@"indent"], newline,
	                [[layout objectForKey:@"attributesFirst"] boolValue]);
	/* NORMA ends the file without a newline, older ones with one. */
	if ([out hasSuffix:newline]) {
		[out deleteCharactersInRange:NSMakeRange([out length] - [newline length], [newline length])];
	}
	[out appendString:[layout objectForKey:@"trailer"] ?: @""];
	NSMutableData *data = [NSMutableData data];
	if ([[layout objectForKey:@"bom"] boolValue]) {
		static const unsigned char bom[] = { 0xEF, 0xBB, 0xBF };
		[data appendBytes:bom length:3];
	}
	[data appendData:[out dataUsingEncoding:NSUTF8StringEncoding]];
	return data;
}

/* Carries the layout of the document a copy was made from. Undo's
 * snapshots are copies, and a restored one should write as the file did. */
static void
ORMCopyLayout(NSXMLDocument *from, NSXMLDocument *to)
{
	@synchronized (ORMLayouts()) {
		NSDictionary *layout = [ORMLayouts() objectForKey:[from rootElement]];
		if (layout != nil && [to rootElement] != nil) {
			[ORMLayouts() setObject:layout forKey:[to rootElement]];
		}
	}
}

#pragma mark Places

/* Where a node was: its parent, and the nodes before and after it there
 * that say something (an element or a comment, not the whitespace between
 * them), or were there and were taken out too. */
@interface ORMXMLPlace : NSObject
@property (nonatomic, strong) NSXMLElement *parent;
@property (nonatomic, strong) NSXMLNode *previous;
@property (nonatomic, strong) NSXMLNode *next;
@end

@implementation ORMXMLPlace
@end

static NSMutableArray<ORMXMLPlaces *> *ORMOpenPlaces;

@implementation ORMXMLPlaces
{
	NSMapTable<NSXMLNode *, ORMXMLPlace *> *_places;
	/* The nodes taken out of each parent and not back, in the order taken. */
	NSMapTable<NSXMLElement *, NSMutableArray<NSXMLNode *> *> *_taken;
	/* The namespaces declared on the root while open, by prefix. */
	NSMutableSet<NSString *> *_declared;
	/* The containers made while open. */
	NSHashTable<NSXMLElement *> *_made;
	/* Each attribute taken away: the name of the one after it, "" for
	 * none, by name, by element. */
	NSMapTable<NSXMLElement *, NSMutableDictionary<NSString *, NSString *> *> *_attributes;
}

- (instancetype)initWithDocument:(NSXMLDocument *)document
{
	if ((self = [super init])) {
		_document = document;
		_places = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality
		                                valueOptions:NSPointerFunctionsStrongMemory];
		_taken = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality
		                               valueOptions:NSPointerFunctionsStrongMemory];
		_declared = [NSMutableSet set];
		_made = [NSHashTable hashTableWithOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality];
		_attributes = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality
		                                    valueOptions:NSPointerFunctionsStrongMemory];
	}
	return self;
}

- (void)open
{
	if (ORMOpenPlaces == nil) {
		ORMOpenPlaces = [NSMutableArray array];
	}
	[ORMOpenPlaces addObject:self];
}

- (void)close
{
	[ORMOpenPlaces removeObjectIdenticalTo:self];
}

- (BOOL)holds:(NSXMLNode *)node
{
	NSXMLDocument *document = _document;
	NSXMLElement *root = [document rootElement];
	for (NSXMLNode *each = node; each != nil; each = [each parent]) {
		if (each == root || each == document) {
			return YES;
		}
	}
	return NO;
}

static BOOL
ORMSays(NSXMLNode *node)
{
	return [node kind] != NSXMLTextKind
		|| [[[node stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] length] > 0;
}

/* The nodes taken out of the parent that are out still. */
- (NSMutableArray<NSXMLNode *> *)takenOutOf:(NSXMLElement *)parent
{
	NSMutableArray *taken = [_taken objectForKey:parent];
	for (NSXMLNode *node in [taken copy]) {
		if ([node parent] != nil) {
			[taken removeObjectIdenticalTo:node];
		}
	}
	return taken;
}

- (void)willDetach:(NSXMLNode *)node
{
	if ([node parent] == nil || ![self holds:node]) {
		return;
	}
	ORMXMLPlace *place = [[ORMXMLPlace alloc] init];
	place.parent = (NSXMLElement *)[node parent];
	for (NSXMLNode *each = [node previousSibling]; each != nil && place.previous == nil; each = [each previousSibling]) {
		place.previous = ORMSays(each) ? each : nil;
	}
	for (NSXMLNode *each = [node nextSibling]; each != nil && place.next == nil; each = [each nextSibling]) {
		place.next = ORMSays(each) ? each : nil;
	}
	/* One taken out beside it before is nearer than what is there. */
	NSMutableArray *taken = [self takenOutOf:place.parent];
	for (NSXMLNode *other in taken) {
		ORMXMLPlace *was = [_places objectForKey:other];
		if (was.next == node) {
			place.previous = other;
		}
		if (was.previous == node) {
			place.next = other;
		}
	}
	[_places setObject:place forKey:node];
	if (taken == nil) {
		taken = [NSMutableArray array];
		[_taken setObject:taken forKey:place.parent];
	}
	[taken removeObjectIdenticalTo:node];
	[taken addObject:node];
}

static BOOL
ORMUses(NSXMLElement *element, NSString *uri)
{
	for (NSXMLNode *child in [element children]) {
		if ([child kind] == NSXMLElementKind
		    && ([[child URI] isEqualToString:uri] || ORMUses((NSXMLElement *)child, uri))) {
			return YES;
		}
	}
	return NO;
}

- (void)dropUnusedDeclarations
{
	NSXMLElement *root = [_document rootElement];
	for (NSString *prefix in [_declared copy]) {
		NSString *uri = [[root namespaceForPrefix:prefix] stringValue];
		if (uri == nil || !ORMUses(root, uri)) {
			[root removeNamespaceForPrefix:prefix];
			[_declared removeObject:prefix];
		}
	}
}

- (void)willRemoveAttribute:(NSString *)name of:(NSXMLElement *)element
{
	NSArray *names = [[element attributes] valueForKey:@"name"];
	NSUInteger index = [names indexOfObject:name];
	if (index == NSNotFound) {
		return;
	}
	NSMutableDictionary *removed = [_attributes objectForKey:element];
	if (removed == nil) {
		removed = [NSMutableDictionary dictionary];
		[_attributes setObject:removed forKey:element];
	}
	[removed setObject:index + 1 < [names count] ? [names objectAtIndex:index + 1] : @"" forKey:name];
}

- (NSUInteger)placeOfAttribute:(NSString *)name in:(NSXMLElement *)element
{
	NSDictionary *removed = [_attributes objectForKey:element];
	NSArray *names = [[element attributes] valueForKey:@"name"];
	NSString *next = [removed objectForKey:name];
	for (NSUInteger steps = 0; [next length] > 0 && steps <= [removed count]; steps++) {
		NSUInteger index = [names indexOfObject:next];
		if (index != NSNotFound) {
			return index;
		}
		next = [removed objectForKey:next];
	}
	return NSNotFound;
}

- (NSXMLElement *)putBackChild:(NSString *)local uri:(NSString *)uri key:(NSString *)key value:(NSString *)value
                            of:(NSXMLElement *)parent
{
	NSXMLElement *found = nil;
	for (NSXMLNode *node in [self takenOutOf:parent]) {
		if ([node kind] == NSXMLElementKind && [[node localName] isEqualToString:local] && [[node URI] isEqualToString:uri]
		    && (key == nil || [ORMAttribute((NSXMLElement *)node, key) isEqualToString:value])) {
			found = (NSXMLElement *)node;
		}
	}
	return found != nil && [self putBack:found] ? found : nil;
}

- (NSXMLElement *)putBackContainer:(NSString *)local uri:(NSString *)uri of:(NSXMLElement *)parent
{
	NSXMLElement *found = nil;
	for (NSXMLNode *node in [self takenOutOf:parent]) {
		if ([node kind] == NSXMLElementKind && [[node localName] isEqualToString:local] && [[node URI] isEqualToString:uri]
		    && !ORMHasElementChildren((NSXMLElement *)node)) {
			found = (NSXMLElement *)node;
		}
	}
	return found != nil && [self putBack:found] ? found : nil;
}

- (void)didMake:(NSXMLElement *)container
{
	[_made addObject:container];
}

- (BOOL)made:(NSXMLElement *)container
{
	return [_made containsObject:container];
}

- (void)didDeclare:(NSString *)prefix
{
	[_declared addObject:prefix];
}

- (BOOL)putBack:(NSXMLNode *)node
{
	if (node == nil) {
		return NO;
	}
	if ([self holds:node]) {
		return YES;
	}
	/* What was taken out with it goes back with it. */
	NSXMLNode *top = node;
	while ([top parent] != nil) {
		top = [top parent];
	}
	ORMXMLPlace *place = [_places objectForKey:top];
	if (place == nil || ![self putBack:place.parent]) {
		return NO;
	}
	NSXMLElement *parent = place.parent;
	/* A container made again since (NORMA writes none empty): what the
	 * old one held goes into it. */
	if ([top kind] == NSXMLElementKind && ORMAttribute((NSXMLElement *)top, @"id") == nil
	    && ORMAttribute((NSXMLElement *)top, @"ref") == nil) {
		NSXMLElement *again = ORMChild(parent, [top URI], [top localName]);
		if (again != nil) {
			for (NSXMLNode *child in [[top children] copy]) {
				[child detach];
				[again addChild:child];
			}
			[_places removeObjectForKey:top];
			return [self holds:node];
		}
	}
	/* After the nearest node that was before it and is there still; else
	 * before the nearest that was after it; else last. */
	NSUInteger index = NSNotFound;
	NSXMLNode *previous = place.previous;
	for (NSUInteger steps = 0; previous != nil && [previous parent] != parent && steps <= [_places count]; steps++) {
		previous = [[_places objectForKey:previous] previous];
	}
	if (previous != nil && [previous parent] == parent) {
		index = [[parent children] indexOfObjectIdenticalTo:previous] + 1;
	} else {
		NSXMLNode *next = place.next;
		for (NSUInteger steps = 0; next != nil && [next parent] != parent && steps <= [_places count]; steps++) {
			next = [[_places objectForKey:next] next];
		}
		if (next != nil && [next parent] == parent) {
			index = [[parent children] indexOfObjectIdenticalTo:next];
		}
	}
	if (index != NSNotFound) {
		[parent insertChild:top atIndex:index];
	} else {
		[parent addChild:top];
	}
	[[_taken objectForKey:parent] removeObjectIdenticalTo:top];
	return [self holds:node];
}

@end

static void
ORMWillRemoveAttribute(NSXMLElement *element, NSString *name)
{
	for (ORMXMLPlaces *places in ORMOpenPlaces) {
		[places willRemoveAttribute:name of:element];
	}
}

static NSUInteger
ORMPlaceOfAttribute(NSXMLElement *element, NSString *name)
{
	for (ORMXMLPlaces *places in ORMOpenPlaces) {
		NSUInteger index = [places placeOfAttribute:name in:element];
		if (index != NSNotFound) {
			return index;
		}
	}
	return NSNotFound;
}

NSXMLElement *
ORMPutBackChild(NSXMLElement *parent, NSString *uri, NSString *local, NSString *key, NSString *value)
{
	for (ORMXMLPlaces *places in ORMOpenPlaces) {
		NSXMLElement *back = [places putBackChild:local uri:uri key:key value:value of:parent];
		if (back != nil) {
			return back;
		}
	}
	return nil;
}

static NSXMLElement *
ORMPutBackContainer(NSXMLElement *parent, NSString *uri, NSString *local)
{
	for (ORMXMLPlaces *places in ORMOpenPlaces) {
		NSXMLElement *back = [places putBackContainer:local uri:uri of:parent];
		if (back != nil) {
			return back;
		}
	}
	return nil;
}

static void
ORMMade(NSXMLElement *container)
{
	for (ORMXMLPlaces *places in ORMOpenPlaces) {
		[places didMake:container];
	}
}

static void
ORMDeclared(NSXMLDocument *document, NSString *prefix)
{
	for (ORMXMLPlaces *places in ORMOpenPlaces) {
		if (places.document == document) {
			[places didDeclare:prefix];
		}
	}
}

void
ORMAddChild(NSXMLElement *parent, NSXMLNode *child)
{
	[parent addChild:child];
}

void
ORMInsertChildAt(NSXMLElement *parent, NSXMLNode *child, NSUInteger index)
{
	[parent insertChild:child atIndex:index];
}

void
ORMDetach(NSXMLNode *node)
{
	if (node == nil) {
		return;
	}
	for (ORMXMLPlaces *places in ORMOpenPlaces) {
		[places willDetach:node];
	}
	[node detach];
}

void
ORMSetText(NSXMLElement *element, NSString *text)
{
	[element setStringValue:text];
}

void
ORMRename(NSXMLElement *element, NSString *name)
{
	[element setName:name];
}

