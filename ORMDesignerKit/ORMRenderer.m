/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORMRenderer.h"

/* Whether the view being drawn is in a dark appearance. */
static BOOL
ORMIsDark(void)
{
#if defined(__APPLE__)
	NSAppearanceName name = [[NSAppearance currentDrawingAppearance]
		bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
	return [name isEqualToString:NSAppearanceNameDarkAqua];
#else
	return NO;
#endif
}

NSColor *
ORMInkColor(void)
{
	return DKNSColor(ORMDiagramInk(ORMIsDark()));
}

NSColor *
ORMPaperColor(void)
{
	return DKNSColor(ORMDiagramPaper(ORMIsDark()));
}

NSColor *
ORMConstraintColor(ORMModality modality)
{
	return DKNSColor(ORMDiagramConstraint(modality, ORMIsDark()));
}

@implementation ORMDiagram (ORMRendering)

- (NSRect)drawingBounds
{
	return [self paintedBoundsOn:[DKAppKitSurface surface]];
}

- (NSSize)readingSizeFor:(NSString *)text
{
	return [self sizeOfReading:text on:[DKAppKitSurface surface]];
}

@end
