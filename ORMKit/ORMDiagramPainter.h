/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMDiagram.h"
#import <DiagramKit/DiagramKit.h>

/* Drawing an ORM2 diagram as NORMA draws it, onto any surface: the editor's
 * view, an SVG file. The notation and its geometry live here; a surface
 * (DiagramKit's DKSurface) only strokes and fills paths and sets text. Everything is in
 * diagram points, flipped: y grows downward, as NORMA's inches do.
 *
 * Object types are rounded rectangles, solid for entity types and dashed
 * for value types. A fact type is a row of role boxes, each joined by a line
 * to the object type that plays it; internal uniqueness constraints are bars
 * over the boxes, mandatory constraints dots where the line meets its object
 * type. External constraints are circles joined to their roles by dashed
 * lines; subtyping is an arrow to the supertype. NORMA keeps none of the
 * lines, so they are drawn from the model each time, each to the nearest of
 * its ends' shapes. An object type or fact type with more than one shape in
 * the model is shaded, as NORMA shades it: a shadow behind each. */

/* The colours, as NORMA has them: constraints violet when alethic, blue
 * when deontic; each with a dark counterpart. What is selected is drawn in
 * DiagramKit's DKColorSelection(). */
DKColor ORMDiagramInk(BOOL dark);
DKColor ORMDiagramPaper(BOOL dark);
DKColor ORMDiagramObjectType(BOOL dark);
DKColor ORMDiagramConstraint(ORMModality modality, BOOL dark);
DKColor ORMDiagramPick(void);
DKColor ORMDiagramError(void);
/* The shadow behind a shape whose element has others, on this diagram or
 * another: NORMA's shading of an element shown more than once. */
DKColor ORMDiagramShadow(BOOL dark);


/* What the canvas has picked out, for the drawing to show: the selected
 * shapes (DiagramKit's selection, by shape id), and what ORM2 adds. */
@interface ORMDrawingState : DKDrawingState
@property (nonatomic, copy) NSSet<NSString *> *selectedRoles;
/* The role sequences a constraint tool is gathering, in order. */
@property (nonatomic, copy) NSArray<NSArray<NSString *> *> *pickedSequences;
/* The model element under the pointer, highlighted. */
@property (nonatomic, copy) NSString *hoverElement;
@end

/* The text a reading shape shows: "was born in", or "◀ is birthplace of"
 * when it reads against the boxes, or "… gave … to …". */

/* The bounds an object type shape needs for its name and reference mode in
 * the diagram's font, as the surface measures it. */
NSSize ORMObjectTypeSizeOn(id<DKSurface> surface, ORMObjectType *type, ORMDiagram *diagram);
/* The size a reading shape needs. */
NSSize ORMReadingSizeOn(id<DKSurface> surface, NSString *text, ORMDiagram *diagram);

@interface ORMDiagram (ORMDrawing)
- (DKFont *)fontBold:(BOOL)bold;

- (ORMShape *)shapeOfObjectType:(ORMObjectType *)type near:(NSPoint)near;

- (BOOL)lineFrom:(ORMShape *)factTypeShape role:(ORMRole *)role atRole:(NSPoint *)atRole atPlayer:(NSPoint *)atPlayer;

- (void)paintOn:(id<DKSurface>)surface state:(ORMDrawingState *)state;

- (NSRect)paintedBoundsOn:(id<DKSurface>)surface;

- (NSString *)SVGDark:(BOOL)dark;
@end

@interface ORMShape (ORMDrawing)
- (NSRect)roleStrip;

- (NSArray<NSValue *> *)roleBoxes;

- (NSRect)boxOfRole:(ORMRole *)role;

- (NSPoint)attachmentOfRole:(ORMRole *)role from:(NSPoint)from;

- (NSString *)displayTextOfReading:(ORMReadingOrder *)order;
@end
