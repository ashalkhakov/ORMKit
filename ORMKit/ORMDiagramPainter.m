/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMDiagramPainter.h"
#import "ORMReadingText.h"
#import "ORMPath.h"
#include <float.h>
#include <math.h>

@interface ORMConstraint (ORMDiagramPainter)
- (NSString *)frequencyText;
@end

@interface ORMObjectType (ORMDiagramPainter)
- (NSString *)referenceModeLine;

- (NSString *)nameLine;
@end

/* A role box, in points: NORMA's 0.16 by 0.11 inches. */
static const double ORMBoxWidth = 0.16 * 72.0;
static const double ORMBoxHeight = 0.11 * 72.0;
/* How far an objectified fact type's outline stands off its boxes. */
static const double ORMObjectifiedPadding = 5.0;

#pragma mark Colours and fonts

DKColor
ORMDiagramInk(BOOL dark)
{
	return dark ? DKColorMake(0.88, 0.88, 0.88, 1) : DKColorMake(0, 0, 0, 1);
}

DKColor
ORMDiagramPaper(BOOL dark)
{
	return dark ? DKColorMake(0.12, 0.12, 0.13, 1) : DKColorMake(1, 1, 1, 1);
}

DKColor
ORMDiagramObjectType(BOOL dark)
{
	return dark ? DKColorMake(0.55, 0.70, 1.0, 1) : DKColorMake(0.0, 0.0, 0.55, 1);
}

DKColor
ORMDiagramConstraint(ORMModality modality, BOOL dark)
{
	if (modality == ORMDeontic) {
		return dark ? DKColorMake(0.40, 0.65, 1.0, 1) : DKColorMake(0.0, 0.35, 0.85, 1);
	}
	return dark ? DKColorMake(0.85, 0.55, 0.95, 1) : DKColorMake(0.50, 0.0, 0.50, 1);
}

DKColor
ORMDiagramPick(void)
{
	return DKColorMake(0.95, 0.55, 0.10, 1);
}

DKColor
ORMDiagramError(void)
{
	return DKColorMake(0.85, 0.10, 0.10, 1);
}

DKColor
ORMDiagramShadow(BOOL dark)
{
	return dark ? DKColorMake(0.40, 0.40, 0.40, 1) : DKColorMake(0.70, 0.70, 0.70, 1);
}

/* NORMA's rounding: a third of the shorter side, at most 9 points. */
static DKPath *
ORMRoundedPath(NSRect rect)
{
	return [DKPath pathWithRoundedRect:rect radius:MIN(MIN(NSHeight(rect), NSWidth(rect)) / 2.6, 9.0)];
}

@implementation ORMDrawingState

- (instancetype)init
{
	if ((self = [super init])) {
		_selectedRoles = [NSSet set];
		_pickedSequences = @[];
	}
	return self;
}

@end

#pragma mark Geometry


#pragma mark Drawing pieces

/* What every drawing function needs. */
typedef struct {
	__unsafe_unretained id<DKSurface> surface;
	__unsafe_unretained ORMDrawingState *state;
	BOOL dark;
	/* The elements with more than one shape in the model: shaded. */
	__unsafe_unretained NSSet<NSString *> *shaded;
} ORMPainting;

@interface ORMShape (ORMDiagramPainter)
- (void)drawObjectTypeIn:(ORMPainting *)p;

- (void)drawFactTypeIn:(ORMPainting *)p;

- (void)drawReadingIn:(ORMPainting *)p;

- (void)drawConstraintIn:(ORMPainting *)p;

- (void)drawNoteIn:(ORMPainting *)p;

- (void)drawRelativeIn:(ORMPainting *)p;

/* A uniqueness bar over the roles the constraint covers, at a level above
 * (or below) the boxes: solid over each covered box, dashed across boxes
 * it skips; doubled for a preferred identifier. */
- (void)drawUniquenessBarIn:(ORMPainting *)p of:(ORMConstraint *)constraint level:(NSUInteger)level selected:(BOOL)selected;

- (void)drawText:(NSString *)text in:(ORMPainting *)p;

- (NSArray<ORMRole *> *)shownRoles;

/* The outline an objectified fact type is drawn in. */
- (NSRect)objectifiedOutline;

/* What stands for the object type on the diagram: its shape, or the
 * objectified fact type's outline. */
- (NSRect)objectTypeRect;

- (NSString *)phraseOfReading:(ORMReadingOrder *)order;
@end

@interface ORMDiagram (ORMDiagramPainter)
- (void)drawSubtypeLinksIn:(ORMPainting *)p;

/* The elements of the shapes on every diagram of the model, seen more than
 * once. */
- (NSSet<NSString *> *)shadedElements;

/* The roles of a constraint's sequence grouped by the fact type shape
 * that shows them, and the point a dashed line goes to for each group. */
- (NSArray<NSValue *> *)attachmentsOfSequence:(NSArray<ORMRole *> *)roles from:(NSPoint)from;
@end

/* NORMA's shading: a shadow down and to the right of the shape. */
static const double ORMShadowOffset = 3.0;

static void
ORMDrawShadow(ORMPainting *p, DKPath *path)
{
	[p->surface fillPath:path color:ORMDiagramShadow(p->dark)];
}

static void
ORMStroke(ORMPainting *p, DKPath *path, DKColor color, double width, DKStrokeStyle style)
{
	[p->surface strokePath:path color:color width:width style:style];
}

static void
ORMDrawCentered(ORMPainting *p, NSString *text, NSRect rect, DKFont *font, DKColor color)
{
	NSSize size = [p->surface sizeOfText:text font:font];
	[p->surface drawText:text at:NSMakePoint(NSMidX(rect), NSMidY(rect) - size.height / 2) font:font color:color
	            centered:YES];
}

static void
ORMDrawSelection(ORMPainting *p, NSRect rect, BOOL rounded)
{
	NSRect outset = NSInsetRect(rect, -2.5, -2.5);
	ORMStroke(p, rounded ? ORMRoundedPath(outset) : [DKPath pathWithRect:outset], DKColorSelection(), 1.5, DKStrokeSolid);
}

static void
ORMDrawDot(ORMPainting *p, NSPoint at, double radius, DKColor color, BOOL filled)
{
	DKPath *dot = [DKPath pathWithOvalInRect:NSMakeRect(at.x - radius, at.y - radius, radius * 2, radius * 2)];
	if (filled) {
		[p->surface fillPath:dot color:color];
	} else {
		[p->surface fillPath:dot color:ORMDiagramPaper(p->dark)];
		ORMStroke(p, dot, color, 1.0, DKStrokeSolid);
	}
}

static NSString *
ORMRingAbbreviation(ORMRingType type)
{
	NSArray *parts = @[ @[ @(ORMRingIrreflexive), @"ir" ], @[ @(ORMRingAsymmetric), @"as" ],
	                    @[ @(ORMRingAntisymmetric), @"ans" ], @[ @(ORMRingIntransitive), @"it" ],
	                    @[ @(ORMRingStronglyIntransitive), @"sit" ], @[ @(ORMRingAcyclic), @"ac" ],
	                    @[ @(ORMRingSymmetric), @"sym" ], @[ @(ORMRingTransitive), @"tr" ],
	                    @[ @(ORMRingReflexive), @"rf" ], @[ @(ORMRingPurelyReflexive), @"prf" ] ];
	NSMutableArray *names = [NSMutableArray array];
	for (NSArray *part in parts) {
		if (type & [[part objectAtIndex:0] unsignedIntegerValue]) {
			[names addObject:[part objectAtIndex:1]];
		}
	}
	return [names componentsJoinedByString:@","];
}

/* NORMA's arrowhead, its size given: smaller than DiagramKit's
 * DKEdgeEndArrow, which grows with the line. */
static void
ORMDrawArrowhead(ORMPainting *p, NSPoint tip, NSPoint from, DKColor color, double size)
{
	double angle = atan2(tip.y - from.y, tip.x - from.x);
	DKPath *head = [DKPath path];
	[head moveTo:tip];
	[head lineTo:NSMakePoint(tip.x - size * cos(angle - 0.45), tip.y - size * sin(angle - 0.45))];
	[head lineTo:NSMakePoint(tip.x - size * cos(angle + 0.45), tip.y - size * sin(angle + 0.45))];
	[head close];
	[p->surface fillPath:head color:color];
}

#pragma mark The diagram

@implementation ORMShape (ORMDrawing)

- (NSRect)roleStrip
{
	NSUInteger count = MAX([[self shownRoles] count], (NSUInteger)1);
	NSRect bounds = self.bounds;
	if (self.orientation == ORMFactTypeHorizontal) {
		double width = ORMBoxWidth * count;
		return NSMakeRect(NSMidX(bounds) - width / 2, NSMidY(bounds) - ORMBoxHeight / 2, width, ORMBoxHeight);
	}
	double height = ORMBoxWidth * count;
	return NSMakeRect(NSMidX(bounds) - ORMBoxHeight / 2, NSMidY(bounds) - height / 2, ORMBoxHeight, height);
}

- (NSArray<NSValue *> *)roleBoxes
{
	NSArray *roles = [self shownRoles];
	NSRect strip = [self roleStrip];
	NSMutableArray *boxes = [NSMutableArray array];
	for (NSUInteger i = 0; i < [roles count]; i++) {
		NSRect box = NSZeroRect;
		switch (self.orientation) {
		case ORMFactTypeHorizontal:
			box = NSMakeRect(NSMinX(strip) + i * ORMBoxWidth, NSMinY(strip), ORMBoxWidth, ORMBoxHeight);
			break;
		case ORMFactTypeVerticalRotatedRight:
			box = NSMakeRect(NSMinX(strip), NSMinY(strip) + i * ORMBoxWidth, ORMBoxHeight, ORMBoxWidth);
			break;
		case ORMFactTypeVerticalRotatedLeft:
			box = NSMakeRect(NSMinX(strip), NSMaxY(strip) - (i + 1) * ORMBoxWidth, ORMBoxHeight, ORMBoxWidth);
			break;
		}
		[boxes addObject:[NSValue valueWithRect:box]];
	}
	return boxes;
}

- (NSRect)boxOfRole:(ORMRole *)role
{
	NSArray *roles = [self shownRoles];
	NSUInteger index = [roles indexOfObjectIdenticalTo:role];
	if (index == NSNotFound) {
		return NSZeroRect;
	}
	return [[[self roleBoxes] objectAtIndex:index] rectValue];
}

- (NSPoint)attachmentOfRole:(ORMRole *)role from:(NSPoint)from
{
	NSRect box = [self boxOfRole:role];
	if (self.orientation == ORMFactTypeHorizontal) {
		return NSMakePoint(NSMidX(box), from.y < NSMidY(box) ? NSMinY(box) : NSMaxY(box));
	}
	return NSMakePoint(from.x < NSMidX(box) ? NSMinX(box) : NSMaxX(box), NSMidY(box));
}

- (NSString *)displayTextOfReading:(ORMReadingOrder *)order
{
	NSString *phrase = [self phraseOfReading:order];
	/* NORMA's marks after a derived fact type's reading: * derived, +
	 * partly; doubled, stored. */
	ORMDerivationRule *rule = order.factType.isDerived ? [order.factType derivationRule] : nil;
	if (rule == nil || [phrase length] == 0) {
		return phrase;
	}
	NSString *mark = rule.isPartial ? @"+" : @"*";
	return [NSString stringWithFormat:@"%@ %@%@", phrase, mark, rule.isStored ? mark : @""];
}

@end

@implementation ORMObjectType (ORMDiagramPainter)

- (NSString *)referenceModeLine
{
	if (self.referenceMode == nil) {
		return nil;
	}
	switch (self.referenceModeKind) {
	case ORMReferenceModePopular:
		return [NSString stringWithFormat:@"(.%@)", self.referenceMode];
	case ORMReferenceModeUnitBased:
		return [NSString stringWithFormat:@"(%@:)", self.referenceMode];
	default:
		return [NSString stringWithFormat:@"(%@)", self.referenceMode];
	}
}

- (NSString *)nameLine
{
	NSMutableString *name = [NSMutableString stringWithString:self.name ?: @""];
	if (self.isIndependent && self.kind != ORMObjectifiedType) {
		[name appendString:@" !"];
	}
	if (self.isExternal) {
		[name appendString:@" ^"];
	}
	return name;
}

@end

@implementation ORMConstraint (ORMDiagramPainter)

- (NSString *)frequencyText
{
	if (self.maxFrequency == self.minFrequency) {
		return [NSString stringWithFormat:@"%lu", (unsigned long)self.minFrequency];
	}
	if (self.maxFrequency == 0) {
		return [NSString stringWithFormat:@"≥%lu", (unsigned long)self.minFrequency];
	}
	if (self.minFrequency <= 1) {
		return [NSString stringWithFormat:@"≤%lu", (unsigned long)self.maxFrequency];
	}
	return [NSString stringWithFormat:@"%lu..%lu", (unsigned long)self.minFrequency,
	        (unsigned long)self.maxFrequency];
}

@end

@implementation ORMObjectType (ORMDrawing)

- (NSSize)shapeSizeOn:(id<DKSurface>)surface diagram:(ORMDiagram *)diagram
{
	DKFont *font = [diagram fontBold:NO];
	NSSize name = [surface sizeOfText:[self nameLine] font:font];
	NSString *mode = [self referenceModeLine];
	NSSize modeSize = mode != nil ? [surface sizeOfText:mode font:font] : NSZeroSize;
	double width = MAX(name.width, modeSize.width) + 12;
	double height = name.height + modeSize.height + 8;
	return NSMakeSize(ceil(MAX(width, 0.36 * 72)), ceil(MAX(height, mode != nil ? 0.359 * 72 : 0.2295 * 72)));
}

@end

@implementation ORMDiagram (ORMDrawing)

- (DKFont *)fontBold:(BOOL)bold
{
	double size = self.baseFontSize > 1 ? self.baseFontSize : 7.0;
	NSString *name = [self.baseFontName length] > 0 ? self.baseFontName : nil;
	return [DKFont fontWithName:name size:size bold:bold];
}

- (ORMShape *)shapeOfObjectType:(ORMObjectType *)type near:(NSPoint)near
{
	if (type == nil) {
		return nil;
	}
	NSMutableArray *candidates = [[self shapesForSubject:type.identifier] mutableCopy];
	if (type.nestedFactType != nil) {
		[candidates addObjectsFromArray:[self shapesForSubject:type.nestedFactType.identifier]];
	}
	ORMShape *best = nil;
	double distance = DBL_MAX;
	for (ORMShape *shape in candidates) {
		if (shape.kind != ORMShapeObjectType && shape.kind != ORMShapeFactType) {
			continue;
		}
		NSRect rect = [shape objectTypeRect];
		double d = hypot(NSMidX(rect) - near.x, NSMidY(rect) - near.y);
		if (d < distance) {
			distance = d;
			best = shape;
		}
	}
	return best;
}

- (BOOL)lineFrom:(ORMShape *)factTypeShape role:(ORMRole *)role atRole:(NSPoint *)atRole atPlayer:(NSPoint *)atPlayer
{
	NSRect box = [factTypeShape boxOfRole:role];
	if (NSIsEmptyRect(box)) {
		return NO;
	}
	NSPoint center = NSMakePoint(NSMidX(box), NSMidY(box));
	ORMShape *player = [self shapeOfObjectType:role.player near:center];
	if (player == nil || player == factTypeShape) {
		return NO;
	}
	NSRect target = [player objectTypeRect];
	NSPoint targetCenter = NSMakePoint(NSMidX(target), NSMidY(target));
	/* A binary's end roles leave from the strip's ends, as NORMA draws
	 * them, when the player lies that way. */
	NSRect strip = [factTypeShape roleStrip];
	NSArray *roles = [factTypeShape shownRoles];
	NSPoint from = DKEdgePoint(box, targetCenter);
	if (factTypeShape.orientation == ORMFactTypeHorizontal && [roles count] > 1) {
		if ([roles firstObject] == role && targetCenter.x < NSMinX(strip)) {
			from = NSMakePoint(NSMinX(box), NSMidY(box));
		} else if ([roles lastObject] == role && targetCenter.x > NSMaxX(strip)) {
			from = NSMakePoint(NSMaxX(box), NSMidY(box));
		} else {
			from = NSMakePoint(NSMidX(box), targetCenter.y < NSMidY(box) ? NSMinY(box) : NSMaxY(box));
		}
	}
	*atRole = from;
	*atPlayer = DKEdgePoint(target, from);
	return YES;
}

- (void)paintOn:(id<DKSurface>)surface state:(ORMDrawingState *)state
{
	ORMDrawingState *drawing = state ?: [[ORMDrawingState alloc] init];
	NSSet *shaded = [self shadedElements];
	ORMPainting painting = { surface, drawing, drawing.dark, shaded };
	ORMPainting *p = &painting;
	[self drawSubtypeLinksIn:p];
	/* Fact types (with their lines) under object types, constraints and
	 * notes over both. */
	for (ORMShape *shape in self.shapes) {
		if (shape.kind == ORMShapeFactType) {
			[shape drawFactTypeIn:p];
		}
	}
	for (ORMShape *shape in self.shapes) {
		if (shape.kind == ORMShapeObjectType) {
			[shape drawObjectTypeIn:p];
		}
	}
	for (ORMShape *shape in self.shapes) {
		switch (shape.kind) {
		case ORMShapeExternalConstraint:
		case ORMShapeFrequencyConstraint:
		case ORMShapeRingConstraint:
		case ORMShapeValueComparisonConstraint:
			[shape drawConstraintIn:p];
			break;
		case ORMShapeModelNote:
			[shape drawNoteIn:p];
			break;
		default:
			break;
		}
	}
	for (ORMShape *shape in self.shapes) {
		for (ORMShape *child in shape.relativeShapes) {
			[child drawRelativeIn:p];
		}
	}
	/* A value type's possible values, when the diagram has no shape of its
	 * own for them. */
	for (ORMShape *shape in self.shapes) {
		ORMObjectType *type = shape.objectType;
		if (type.valueConstraint == nil || type.kind != ORMValueType) {
			continue;
		}
		BOOL shown = NO;
		for (ORMShape *child in shape.relativeShapes) {
			shown = shown || child.kind == ORMShapeValueConstraint;
		}
		if (!shown) {
			DKFont *font = [self fontBold:NO];
			NSString *text = [type.valueConstraint displayText];
			NSSize size = [surface sizeOfText:text font:font];
			[surface drawText:text at:NSMakePoint(NSMaxX(shape.bounds), NSMinY(shape.bounds) - size.height) font:font
			            color:ORMDiagramConstraint(ORMAlethic, painting.dark)
			         centered:YES];
		}
	}
}

- (NSRect)paintedBoundsOn:(id<DKSurface>)surface
{
	NSRect bounds = [self extent];
	for (ORMShape *shape in self.shapes) {
		if (shape.kind == ORMShapeFactType && shape.factType.objectifyingType != nil) {
			bounds = NSUnionRect(bounds, NSInsetRect([shape objectifiedOutline], 0, -14));
		}
		for (ORMShape *child in shape.relativeShapes) {
			if (child.kind == ORMShapeReading && [child.subject isKindOfClass:[ORMReadingOrder class]]) {
				NSSize size = [self sizeOfReading:[shape displayTextOfReading:child.subject] on:surface];
				bounds = NSUnionRect(bounds, NSMakeRect(NSMinX(child.bounds), NSMinY(child.bounds), size.width,
				                                        size.height));
			}
		}
	}
	return NSInsetRect(bounds, -12, -12);
}

- (NSString *)SVGDark:(BOOL)dark
{
	/* The bounds measured as the SVG sets text, then the drawing. */
	NSRect bounds = [self paintedBoundsOn:[[DKSVGSurface alloc] init]];
	DKSVGSurface *surface = [[DKSVGSurface alloc] initWithBounds:bounds];
	surface.title = self.name;
	surface.background = ORMDiagramPaper(dark);
	ORMDrawingState *state = [[ORMDrawingState alloc] init];
	state.forPrinting = YES;
	state.dark = dark;
	[self paintOn:surface state:state];
	return [surface SVGString];
}

- (NSSize)sizeOfReading:(NSString *)text on:(id<DKSurface>)surface
{
	NSSize size = [surface sizeOfText:text font:[self fontBold:NO]];
	return NSMakeSize(ceil(size.width + 2), ceil(size.height));
}

@end

@implementation ORMShape (ORMDiagramPainter)

- (NSArray<ORMRole *> *)shownRoles
{
	NSMutableArray *roles = [NSMutableArray array];
	for (ORMRole *role in self.roleDisplayOrder) {
		if (!role.player.isImplicitBooleanValue) {
			[roles addObject:role];
		}
	}
	return roles;
}

/* The outline an objectified fact type is drawn in. */
- (NSRect)objectifiedOutline
{
	return NSInsetRect([self roleStrip], -ORMObjectifiedPadding - 3, -ORMObjectifiedPadding);
}

/* What stands for the object type on the diagram: its shape, or the
 * objectified fact type's outline. */
- (NSRect)objectTypeRect
{
	if (self.kind == ORMShapeFactType) {
		return [self objectifiedOutline];
	}
	return self.bounds;
}

- (NSString *)phraseOfReading:(ORMReadingOrder *)order
{
	ORMReading *reading = [order.readings firstObject];
	if (reading == nil) {
		return @"";
	}
	NSArray *shown = [self shownRoles];
	ORMReadingText *text = [reading parsedText];
	if (text == nil) {
		return reading.text;
	}
	/* A binary or unary reading in its boxes' order loses its
	 * placeholders; one against them is marked so. */
	BOOL simple = [shown count] <= 2;
	/* The boxes as they are seen: down, on a fact type turned left, from
	 * the bottom. Against them, a reading is marked: ◀ across, ▲ down. */
	BOOL vertical = self.orientation != ORMFactTypeHorizontal;
	NSArray *seen = self.orientation == ORMFactTypeVerticalRotatedLeft ? [[shown reverseObjectEnumerator] allObjects] : shown;
	BOOL along = [order.roles isEqualToArray:seen];
	BOOL against = [shown count] == 2 && [order.roles isEqualToArray:[[seen reverseObjectEnumerator] allObjects]];
	if (simple && (along || against || [shown count] == 1)) {
		NSString *phrase = [text expandWithNames:^NSString *(NSUInteger index, NSString *pre, NSString *post) {
			(void)index;
			return [NSString stringWithFormat:@"%@%@", pre ?: @"", post ?: @""];
		}];
		phrase = [phrase stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
		return against ? [(vertical ? @"▲ " : @"◀ ") stringByAppendingString:phrase] : phrase;
	}
	NSString *phrase = [text expandWithNames:^NSString *(NSUInteger index, NSString *pre, NSString *post) {
		(void)index;
		return [NSString stringWithFormat:@"%@…%@", pre ?: @"", post ?: @""];
	}];
	return [phrase stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
}

- (void)drawObjectTypeIn:(ORMPainting *)p
{
	ORMObjectType *type = self.objectType;
	if (type == nil) {
		return;
	}
	ORMDrawingState *state = p->state;
	NSRect rect = NSInsetRect(self.bounds, 0.5, 0.5);
	DKPath *outline = ORMRoundedPath(rect);
	if ([p->shaded containsObject:type.identifier]) {
		ORMDrawShadow(p, ORMRoundedPath(NSOffsetRect(rect, ORMShadowOffset, ORMShadowOffset)));
	}
	[p->surface fillPath:outline color:ORMDiagramPaper(p->dark)];
	ORMStroke(p, outline, ORMDiagramObjectType(p->dark), 1.0, type.kind == ORMValueType ? DKStrokeDashed : DKStrokeSolid);
	DKFont *font = [self.diagram fontBold:NO];
	DKColor ink = ORMDiagramInk(p->dark);
	NSString *name = [type nameLine];
	NSString *mode = [type referenceModeLine];
	if (mode == nil) {
		ORMDrawCentered(p, name, rect, font, ink);
	} else {
		NSSize nameSize = [p->surface sizeOfText:name font:font];
		NSSize modeSize = [p->surface sizeOfText:mode font:font];
		double top = NSMidY(rect) - (nameSize.height + modeSize.height) / 2;
		[p->surface drawText:name at:NSMakePoint(NSMidX(rect), top) font:font color:ink centered:YES];
		[p->surface drawText:mode at:NSMakePoint(NSMidX(rect), top + nameSize.height) font:font color:ink centered:YES];
	}
	if ([state showsSelected:self.identifier]) {
		ORMDrawSelection(p, self.bounds, YES);
	}
	if (!state.forPrinting && [state.hoverElement isEqualToString:type.identifier]) {
		ORMStroke(p, ORMRoundedPath(NSInsetRect(self.bounds, -1.5, -1.5)),
		          DKColorWithAlpha(DKColorSelection(), 0.4), 1.0, DKStrokeSolid);
	}
}

- (void)drawFactTypeIn:(ORMPainting *)p
{
	ORMFactType *fact = self.factType;
	if (fact == nil) {
		return;
	}
	ORMDrawingState *state = p->state;
	ORMDiagram *diagram = self.diagram;
	NSArray *roles = [self shownRoles];
	NSArray *boxes = [self roleBoxes];
	DKColor ink = ORMDiagramInk(p->dark);
	DKColor paper = ORMDiagramPaper(p->dark);

	/* The lines to the players first, under everything. */
	for (ORMRole *role in roles) {
		NSPoint atRole;
		NSPoint atPlayer;
		if (![diagram lineFrom:self role:role atRole:&atRole atPlayer:&atPlayer]) {
			continue;
		}
		ORMStroke(p, [DKPath pathWithLineFrom:atRole to:atPlayer], ink, 0.75, DKStrokeSolid);
		if (role.isMandatory) {
			ORMModality modality = ORMAlethic;
			for (ORMConstraint *constraint in role.constraints) {
				if (constraint.kind == ORMMandatoryConstraint && constraint.isSimple) {
					modality = constraint.modality;
				}
			}
			NSPoint direction = NSMakePoint(atRole.x - atPlayer.x, atRole.y - atPlayer.y);
			double length = MAX(hypot(direction.x, direction.y), 0.001);
			NSPoint dot = NSMakePoint(atPlayer.x + direction.x / length * 2.6, atPlayer.y + direction.y / length * 2.6);
			ORMDrawDot(p, dot, 2.3, ORMDiagramConstraint(modality, p->dark), modality == ORMAlethic);
		}
	}

	if (fact.objectifyingType != nil) {
		NSRect outline = [self objectifiedOutline];
		DKPath *path = ORMRoundedPath(outline);
		[p->surface fillPath:path color:paper];
		ORMStroke(p, path, ORMDiagramObjectType(p->dark), 1.0, DKStrokeSolid);
		DKFont *font = [diagram fontBold:NO];
		NSString *name = [NSString stringWithFormat:@"\"%@\"", fact.objectifyingType.name];
		NSSize size = [p->surface sizeOfText:name font:font];
		BOOL hasLabelShape = NO;
		for (ORMShape *child in self.relativeShapes) {
			if (child.kind == ORMShapeObjectifiedFactTypeName) {
				hasLabelShape = YES;
				[p->surface drawText:name at:child.bounds.origin font:font color:ink centered:NO];
			}
		}
		if (!hasLabelShape) {
			[p->surface drawText:name at:NSMakePoint(NSMidX(outline), NSMinY(outline) - size.height - 1) font:font
			               color:ink
			            centered:YES];
		}
	}

	if ([p->shaded containsObject:fact.identifier] && [boxes count] > 0) {
		NSRect row = NSZeroRect;
		for (NSValue *box in boxes) {
			row = NSIsEmptyRect(row) ? [box rectValue] : NSUnionRect(row, [box rectValue]);
		}
		ORMDrawShadow(p, [DKPath pathWithRect:NSOffsetRect(row, ORMShadowOffset, ORMShadowOffset)]);
	}
	for (NSUInteger i = 0; i < [boxes count]; i++) {
		NSRect box = [[boxes objectAtIndex:i] rectValue];
		ORMRole *role = [roles objectAtIndex:i];
		DKColor fill = paper;
		if (!state.forPrinting && [state.selectedRoles containsObject:role.identifier]) {
			fill = DKColorWithAlpha(DKColorSelection(), 0.30);
		}
		for (NSUInteger s = 0; s < [state.pickedSequences count]; s++) {
			if ([[state.pickedSequences objectAtIndex:s] containsObject:role.identifier]) {
				fill = DKColorWithAlpha(ORMDiagramPick(), 0.45);
			}
		}
		DKPath *boxPath = [DKPath pathWithRect:box];
		[p->surface fillPath:boxPath color:fill];
		ORMStroke(p, boxPath, ink, 0.75, DKStrokeSolid);
		/* The picked role's place in its sequence, for the constraint
		 * being made. */
		for (NSUInteger s = 0; s < [state.pickedSequences count]; s++) {
			NSUInteger place = [[state.pickedSequences objectAtIndex:s] indexOfObject:role.identifier];
			if (place != NSNotFound) {
				NSString *label = [state.pickedSequences count] > 1
					? [NSString stringWithFormat:@"%lu.%lu", (unsigned long)s + 1, (unsigned long)place + 1]
					: [NSString stringWithFormat:@"%lu", (unsigned long)place + 1];
				ORMDrawCentered(p, label, box, [DKFont fontWithName:nil size:5.5 bold:NO], ink);
			}
		}
	}

	/* Internal uniqueness: one bar a level, the narrower nearer. */
	NSMutableArray *uniqueness = [NSMutableArray array];
	for (ORMConstraint *constraint in fact.internalConstraints) {
		if (constraint.kind == ORMUniquenessConstraint && !constraint.isImplied) {
			[uniqueness addObject:constraint];
		}
	}
	[uniqueness sortUsingComparator:^NSComparisonResult(ORMConstraint *a, ORMConstraint *b) {
		NSUInteger na = [[a allRoles] count];
		NSUInteger nb = [[b allRoles] count];
		return na < nb ? NSOrderedAscending : na > nb ? NSOrderedDescending : NSOrderedSame;
	}];
	NSUInteger level = 0;
	for (ORMConstraint *constraint in uniqueness) {
		BOOL selected = !state.forPrinting && [state.hoverElement isEqualToString:constraint.identifier];
		[self drawUniquenessBarIn:p of:constraint level:level++ selected:selected];
	}

	if ([state showsSelected:self.identifier]) {
		ORMDrawSelection(p, fact.objectifyingType != nil ? [self objectifiedOutline]
		                                                  : NSInsetRect([self roleStrip], -3, -3),
		                 fact.objectifyingType != nil);
	}
}

- (void)drawReadingIn:(ORMPainting *)p
{
	ORMShape *factTypeShape = self.parent;
	ORMReadingOrder *order = [self.subject isKindOfClass:[ORMReadingOrder class]] ? self.subject : nil;
	if (order == nil || factTypeShape == nil) {
		return;
	}
	NSString *text = [factTypeShape displayTextOfReading:order];
	DKFont *font = [self.diagram fontBold:NO];
	[p->surface drawText:text at:self.bounds.origin font:font color:ORMDiagramInk(p->dark) centered:NO];
	if ([p->state showsSelected:self.identifier]) {
		NSSize size = [p->surface sizeOfText:text font:font];
		ORMDrawSelection(p, NSMakeRect(NSMinX(self.bounds), NSMinY(self.bounds), size.width, size.height), NO);
	}
}

- (void)drawConstraintIn:(ORMPainting *)p
{
	ORMConstraint *constraint = self.constraint;
	if (constraint == nil) {
		return;
	}
	ORMDiagram *diagram = self.diagram;
	/* An exclusive-or's mandatory half is drawn with its exclusion. */
	if (constraint.kind == ORMMandatoryConstraint && constraint.exclusiveOrPartner != nil
	    && [diagram shapeForSubject:constraint.exclusiveOrPartner.identifier] != nil) {
		return;
	}
	BOOL selected = [p->state showsSelected:self.identifier];
	DKColor color = selected ? DKColorSelection() : ORMDiagramConstraint(constraint.modality, p->dark);
	NSRect rect = self.bounds;
	NSPoint center = NSMakePoint(NSMidX(rect), NSMidY(rect));

	/* Dashed lines to the roles; a subset's to its superset sequence ends
	 * in an arrow. */
	for (NSUInteger s = 0; s < [constraint.roleSequences count]; s++) {
		ORMRoleSequence *sequence = [constraint.roleSequences objectAtIndex:s];
		for (NSValue *value in [diagram attachmentsOfSequence:sequence.roles from:center]) {
			NSPoint end = [value pointValue];
			NSPoint start = DKEdgePoint(rect, end);
			ORMStroke(p, [DKPath pathWithLineFrom:start to:end], color, 0.75, DKStrokeDashed);
			if (constraint.kind == ORMSubsetConstraint && s == 1) {
				ORMDrawArrowhead(p, end, start, color, 4.5);
			}
		}
	}

	DKPath *circle = [DKPath pathWithOvalInRect:NSInsetRect(rect, 0.5, 0.5)];
	if (constraint.kind != ORMFrequencyConstraint) {
		[p->surface fillPath:circle color:ORMDiagramPaper(p->dark)];
		ORMStroke(p, circle, color, 1.0, DKStrokeSolid);
	}
	double inset = NSWidth(rect) * 0.28;
	NSRect inner = NSInsetRect(rect, inset, inset);
	DKFont *symbol = [DKFont fontWithName:nil size:MAX(NSHeight(rect) * 0.55, 5) bold:NO];
	switch (constraint.kind) {
	case ORMUniquenessConstraint: {
		BOOL preferred = constraint.preferredIdentifierFor != nil;
		double y = NSMidY(rect);
		ORMStroke(p, [DKPath pathWithLineFrom:NSMakePoint(NSMinX(inner) - 1, preferred ? y - 1.2 : y)
		                                to:NSMakePoint(NSMaxX(inner) + 1, preferred ? y - 1.2 : y)],
		          color, 1.0, DKStrokeSolid);
		if (preferred) {
			ORMStroke(p, [DKPath pathWithLineFrom:NSMakePoint(NSMinX(inner) - 1, y + 1.2)
			                                to:NSMakePoint(NSMaxX(inner) + 1, y + 1.2)],
			          color, 1.0, DKStrokeSolid);
		}
		break;
	}
	case ORMMandatoryConstraint:
		ORMDrawDot(p, center, NSWidth(rect) * 0.16, color, constraint.modality == ORMAlethic);
		break;
	case ORMExclusionConstraint:
		ORMStroke(p, [DKPath pathWithLineFrom:NSMakePoint(NSMinX(inner), NSMinY(inner))
		                                to:NSMakePoint(NSMaxX(inner), NSMaxY(inner))],
		          color, 1.0, DKStrokeSolid);
		ORMStroke(p, [DKPath pathWithLineFrom:NSMakePoint(NSMinX(inner), NSMaxY(inner))
		                                to:NSMakePoint(NSMaxX(inner), NSMinY(inner))],
		          color, 1.0, DKStrokeSolid);
		if (constraint.exclusiveOrPartner != nil) {
			ORMDrawDot(p, center, NSWidth(rect) * 0.12, color, YES);
		}
		break;
	case ORMSubsetConstraint:
		ORMDrawCentered(p, @"⊆", rect, symbol, color);
		break;
	case ORMEqualityConstraint:
		ORMDrawCentered(p, @"=", rect, symbol, color);
		break;
	case ORMRingConstraint:
		ORMDrawCentered(p, ORMRingAbbreviation(constraint.ringType), rect,
		                [DKFont fontWithName:nil size:MAX(NSHeight(rect) * 0.32, 4) bold:NO], color);
		break;
	case ORMFrequencyConstraint:
		ORMDrawCentered(p, [constraint frequencyText], rect, [diagram fontBold:NO], color);
		break;
	case ORMValueComparisonConstraint: {
		NSDictionary *operators = @{ @"Equal": @"=", @"NotEqual": @"≠", @"LessThan": @"<",
		                             @"LessThanOrEqual": @"≤", @"GreaterThan": @">",
		                             @"GreaterThanOrEqual": @"≥" };
		ORMDrawCentered(p, [operators objectForKey:constraint.comparisonOperator] ?: @"?", rect, symbol, color);
		break;
	}
	}
	if (selected) {
		ORMDrawSelection(p, rect, NO);
	}
}

- (void)drawNoteIn:(ORMPainting *)p
{
	ORMModelNote *note = [self.subject isKindOfClass:[ORMModelNote class]] ? self.subject : nil;
	if (note == nil) {
		return;
	}
	ORMDiagram *diagram = self.diagram;
	DKColor ink = ORMDiagramInk(p->dark);
	NSRect rect = self.bounds;
	for (ORMElement *element in note.referencedElements) {
		ORMShape *target = [diagram shapeForSubject:element.identifier];
		if (target != nil) {
			NSPoint end = DKEdgePoint(target.bounds, [self center]);
			ORMStroke(p, [DKPath pathWithLineFrom:DKEdgePoint(rect, end) to:end], ink, 0.6, DKStrokeDashed);
		}
	}
	double fold = MIN(5.0, NSHeight(rect) / 2);
	DKPath *path = [DKPath path];
	[path moveTo:NSMakePoint(NSMinX(rect), NSMinY(rect))];
	[path lineTo:NSMakePoint(NSMaxX(rect) - fold, NSMinY(rect))];
	[path lineTo:NSMakePoint(NSMaxX(rect), NSMinY(rect) + fold)];
	[path lineTo:NSMakePoint(NSMaxX(rect), NSMaxY(rect))];
	[path lineTo:NSMakePoint(NSMinX(rect), NSMaxY(rect))];
	[path close];
	/* The paper with a touch of yellow. */
	DKColor paper = ORMDiagramPaper(p->dark);
	DKColor fill = DKColorMake(paper.r * 0.94 + 0.06, paper.g * 0.94 + 0.06 * 0.85, paper.b * 0.94, 1);
	[p->surface fillPath:path color:fill];
	ORMStroke(p, path, ink, 0.6, DKStrokeSolid);
	[p->surface drawText:note.text inRect:NSInsetRect(rect, 2, 1) font:[diagram fontBold:NO]
	               color:ink];
	if ([p->state showsSelected:self.identifier]) {
		ORMDrawSelection(p, rect, NO);
	}
}

- (void)drawRelativeIn:(ORMPainting *)p
{
	switch (self.kind) {
	case ORMShapeReading:
		[self drawReadingIn:p];
		break;
	case ORMShapeValueConstraint: {
		ORMValueConstraint *constraint = [self.subject isKindOfClass:[ORMValueConstraint class]] ? self.subject : nil;
		if (constraint == nil) {
			constraint = self.parent.objectType.valueConstraint;
		}
		if (constraint != nil) {
			[self drawText:[constraint displayText] in:p];
		}
		break;
	}
	case ORMShapeRoleName: {
		ORMRole *role = [self.subject isKindOfClass:[ORMRole class]] ? self.subject : nil;
		if ([role.name length] > 0) {
			[self drawText:[NSString stringWithFormat:@"[%@]", role.name] in:p];
		}
		break;
	}
	default:
		break;
	}
	for (ORMShape *child in self.relativeShapes) {
		[child drawRelativeIn:p];
	}
}

/* A uniqueness bar over the roles the constraint covers, at a level above
 * (or below) the boxes: solid over each covered box, dashed across boxes
 * it skips; doubled for a preferred identifier. */
- (void)drawUniquenessBarIn:(ORMPainting *)p of:(ORMConstraint *)constraint level:(NSUInteger)level selected:(BOOL)selected
{
	NSArray *roles = [self shownRoles];
	NSArray *boxes = [self roleBoxes];
	NSSet *covered = [NSSet setWithArray:[constraint allRoles]];
	NSInteger first = -1;
	NSInteger last = -1;
	for (NSUInteger i = 0; i < [roles count]; i++) {
		if ([covered containsObject:[roles objectAtIndex:i]]) {
			first = first < 0 ? (NSInteger)i : first;
			last = (NSInteger)i;
		}
	}
	if (first < 0) {
		return;
	}
	DKColor color = selected ? DKColorSelection() : ORMDiagramConstraint(constraint.modality, p->dark);
	BOOL preferred = constraint.preferredIdentifierFor != nil;
	BOOL horizontal = self.orientation == ORMFactTypeHorizontal;
	double offset = 2.5 + level * 3.5;
	for (NSInteger i = first; i <= last; i++) {
		NSRect box = [[boxes objectAtIndex:(NSUInteger)i] rectValue];
		BOOL isCovered = [covered containsObject:[roles objectAtIndex:(NSUInteger)i]];
		NSPoint a;
		NSPoint b;
		if (horizontal) {
			double y = self.constraintsBelow ? NSMaxY(box) + offset : NSMinY(box) - offset;
			a = NSMakePoint(NSMinX(box) + 1.2, y);
			b = NSMakePoint(NSMaxX(box) - 1.2, y);
		} else {
			double x = NSMinX(box) - offset;
			a = NSMakePoint(x, NSMinY(box) + 1.2);
			b = NSMakePoint(x, NSMaxY(box) - 1.2);
		}
		ORMStroke(p, [DKPath pathWithLineFrom:a to:b], color, 1.0, isCovered ? DKStrokeSolid : DKStrokeDashed);
		if (preferred && isCovered) {
			double shift = 1.6;
			NSPoint c = horizontal ? NSMakePoint(a.x, a.y + (self.constraintsBelow ? shift : -shift))
			                       : NSMakePoint(a.x - shift, a.y);
			NSPoint d = horizontal ? NSMakePoint(b.x, b.y + (self.constraintsBelow ? shift : -shift))
			                       : NSMakePoint(b.x - shift, b.y);
			ORMStroke(p, [DKPath pathWithLineFrom:c to:d], color, 1.0, DKStrokeSolid);
		}
	}
}

- (void)drawText:(NSString *)text in:(ORMPainting *)p
{
	DKFont *font = [self.diagram fontBold:NO];
	[p->surface drawText:text at:self.bounds.origin font:font color:ORMDiagramConstraint(ORMAlethic, p->dark)
	            centered:NO];
	if ([p->state showsSelected:self.identifier]) {
		NSSize size = [p->surface sizeOfText:text font:font];
		ORMDrawSelection(p, NSMakeRect(NSMinX(self.bounds), NSMinY(self.bounds), size.width, size.height), NO);
	}
}

@end

@implementation ORMDiagram (ORMDiagramPainter)

/* The elements of the shapes on every diagram of the model, seen more than
 * once. */
- (NSSet<NSString *> *)shadedElements
{
	NSArray *diagrams = self.model.diagrams ?: @[ self ];
	NSCountedSet *seen = [NSCountedSet set];
	for (ORMDiagram *each in diagrams) {
		for (ORMShape *shape in each.shapes) {
			if ((shape.kind == ORMShapeObjectType || shape.kind == ORMShapeFactType) && shape.subjectId != nil) {
				[seen addObject:shape.subjectId];
			}
		}
	}
	NSMutableSet *shaded = [NSMutableSet set];
	for (NSString *subject in seen) {
		if ([seen countForObject:subject] > 1) {
			[shaded addObject:subject];
		}
	}
	return shaded;
}

/* The roles of a constraint's sequence grouped by the fact type shape
 * that shows them, and the point a dashed line goes to for each group. */
- (NSArray<NSValue *> *)attachmentsOfSequence:(NSArray<ORMRole *> *)roles from:(NSPoint)from
{
	NSMutableArray *points = [NSMutableArray array];
	NSMutableArray *facts = [NSMutableArray array];
	for (ORMRole *role in roles) {
		if (role.factType != nil && [facts indexOfObjectIdenticalTo:role.factType] == NSNotFound) {
			[facts addObject:role.factType];
		}
	}
	for (ORMFactType *fact in facts) {
		ORMShape *shape = nil;
		double distance = DBL_MAX;
		for (ORMShape *candidate in [self shapesForSubject:fact.identifier]) {
			double d = hypot(NSMidX(candidate.bounds) - from.x, NSMidY(candidate.bounds) - from.y);
			if (candidate.kind == ORMShapeFactType && d < distance) {
				distance = d;
				shape = candidate;
			}
		}
		if (shape == nil) {
			continue;
		}
		NSRect span = NSZeroRect;
		for (ORMRole *role in roles) {
			if (role.factType == fact) {
				NSRect box = [shape boxOfRole:role];
				span = NSIsEmptyRect(span) ? box : NSUnionRect(span, box);
			}
		}
		if (NSIsEmptyRect(span)) {
			continue;
		}
		[points addObject:[NSValue valueWithPoint:DKEdgePoint(span, from)]];
	}
	return points;
}

- (void)drawSubtypeLinksIn:(ORMPainting *)p
{
	/* One arrow a subtyping, however many shapes either end has: between
	 * the closest of them. */
	NSMutableSet *drawn = [NSMutableSet set];
	for (ORMShape *shape in self.shapes) {
		ORMObjectType *sub = shape.objectType;
		if (sub == nil) {
			continue;
		}
		for (ORMFactType *fact in sub.supertypeFacts) {
			if ([drawn containsObject:fact.identifier]) {
				continue;
			}
			[drawn addObject:fact.identifier];
			ORMObjectType *sup = [fact supertype];
			ORMShape *from = nil;
			ORMShape *target = nil;
			double distance = DBL_MAX;
			for (ORMShape *each in [self shapesForSubject:sub.identifier]) {
				if (each.kind != ORMShapeObjectType) {
					continue;
				}
				ORMShape *nearest = [self shapeOfObjectType:sup near:[each center]];
				if (nearest == nil) {
					continue;
				}
				NSRect rect = [nearest objectTypeRect];
				double d = hypot(NSMidX(rect) - [each center].x, NSMidY(rect) - [each center].y);
				if (d < distance) {
					distance = d;
					from = each;
					target = nearest;
				}
			}
			if (target == nil) {
				continue;
			}
			NSRect to = [target objectTypeRect];
			NSPoint end = DKEdgePoint(to, [from center]);
			NSPoint start = DKEdgePoint(from.bounds, NSMakePoint(NSMidX(to), NSMidY(to)));
			DKColor color = ORMDiagramConstraint(ORMAlethic, p->dark);
			ORMStroke(p, [DKPath pathWithLineFrom:start to:end], color, 1.6,
			          fact.providesPreferredIdentifier ? DKStrokeSolid : DKStrokeDashed);
			ORMDrawArrowhead(p, end, start, color, 6.0);
		}
	}
}

@end
