/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORM2EditorViewController.h"
#import <objc/runtime.h>
#import <UDCodeKit/UDCodeDocument.h>
#import <UDPieceTable/UDTextModel.h>
#import "ORMModelViewController.h"
#import "ORM2Document.h"
#import "ORMPane.h"

/* The model's issues, among the document's diagnostics. */
static UDDiagnosticSource const ORM2IssueSource = @"orm2";

/* The tab's view (ORM2Editor.xib): its controller after it in the chain,
 * wherever UDCode puts it, so the Editor menu's items and Undo reach the
 * tab. AppKit puts a view controller there by itself (since 10.10),
 * gnustep-gui does not; and a view put in another is given its superview
 * as the next responder again. */
@interface ORM2EditorView : NSView
@property (nonatomic, weak) IBOutlet NSResponder *controller;
@end

@implementation ORM2EditorView

- (void)setNextResponder:(NSResponder *)responder
{
	NSResponder *controller = self.controller;
	if (controller == nil || responder == controller) {
		[super setNextResponder:responder];
		return;
	}
	[controller setNextResponder:responder];
	[super setNextResponder:controller];
}

@end

@interface ORM2EditorViewController ()
@property (nonatomic, weak) IBOutlet NSView *problemView;
@property (nonatomic, weak) IBOutlet NSTextField *problemLabel;
@property (nonatomic, readwrite, strong) ORMModelViewController *modelController;
@property (nonatomic, readwrite, copy) NSString *problem;
@end

@implementation ORM2EditorViewController
{
	__weak id<UDWorkbench> _workbench;
	/* Each issue's element, by its diagnostic's line and message. */
	NSMutableDictionary<NSString *, NSString *> *_issueElements;
}

/* The tabs there are, held weakly: a flow's tab finds its model's. */
static NSHashTable<ORM2EditorViewController *> *ORM2Editors;

+ (ORM2EditorViewController *)editorShowingURL:(NSURL *)url
{
	/* Symbolic links resolved: /tmp is /private/tmp. */
	NSString *path = [[url URLByResolvingSymlinksInPath] path];
	for (ORM2EditorViewController *editor in [ORM2Editors allObjects]) {
		if (path != nil && [[[editor.document.fileURL URLByResolvingSymlinksInPath] path] isEqualToString:path]) {
			return editor;
		}
	}
	return nil;
}

- (instancetype)initWithDocument:(UDCodeDocument *)document workbench:(id<UDWorkbench>)workbench
{
	if ((self = [super initWithNibName:@"ORM2Editor" bundle:[NSBundle bundleForClass:[ORM2EditorViewController class]]])) {
		if (ORM2Editors == nil) {
			ORM2Editors = [NSHashTable weakObjectsHashTable];
		}
		[ORM2Editors addObject:self];
		_document = document;
		_workbench = workbench;
		NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
		[center addObserver:self selector:@selector(textDidChange:) name:UDTextModelDidChangeNotification
		             object:document.textModel];
		id custom = document.customDocument;
		if ([custom isKindOfClass:[ORM2Document class]]) {
			_model = custom;
			[center addObserver:self selector:@selector(modelDidChange:) name:UDCustomDocumentDidChangeNotification
			             object:custom];
			[self showEditor:_model.editor];
		} else {
			NSString *problem = nil;
			[ORM2Document editorOfData:[[document.textModel getValue] dataUsingEncoding:NSUTF8StringEncoding]
			               undoManager:nil problem:&problem];
			self.problem = problem ?: @"This is not an ORM model that can be shown.";
		}
	}
	return self;
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[NSObject cancelPreviousPerformRequestsWithTarget:self];
}

- (void)loadView
{
	[super loadView];
	[self show];
}

#pragma mark The model

/* The editor shown: the first, or another the model has now (its text
 * applied, reverted, or that undone), the diagram, selection and
 * inspected element kept where they still are. */
- (void)showEditor:(ORMEditor *)editor
{
	ORMModelViewController *controller = _modelController;
	if (controller == nil) {
		self.modelController = [[ORMModelViewController alloc] initHostedWithEditor:editor];
		_modelController.documentURL = _document.fileURL;
		__weak ORM2EditorViewController *weakSelf = self;
		_modelController.modelChangeHandler = ^{
			[weakSelf scheduleIssues];
		};
		_modelController.showLowerHandler = ^(NSViewController *pane) {
			ORM2EditorViewController *strongSelf = weakSelf;
			[strongSelf->_workbench showEditorBottomPane:pane];
		};
		_modelController.insertChosenHandler = ^{
			ORM2EditorViewController *strongSelf = weakSelf;
			[strongSelf->_workbench closeLibrary];
		};
		[self show];
		[self scheduleIssues];
		return;
	}
	NSString *diagram = controller.canvas.diagramId;
	NSArray *selected = [controller.canvas selectedElements] ?: @[];
	NSString *inspected = controller.inspector.elementId;
	controller.documentURL = _document.fileURL;
	controller.editor = editor;
	ORMModel *model = editor.model;
	if (diagram != nil && [model elementWithId:diagram] != nil) {
		[controller openDiagram:diagram];
	}
	NSMutableArray *kept = [NSMutableArray array];
	for (NSString *element in selected) {
		if ([model elementWithId:element] != nil) {
			[kept addObject:element];
		}
	}
	if ([kept count] > 0) {
		[controller.canvas selectElements:kept];
	} else if (inspected != nil && [model elementWithId:inspected] != nil) {
		controller.inspector.elementId = inspected;
	}
	[self scheduleIssues];
}

- (void)modelDidChange:(NSNotification *)notification
{
	(void)notification;
	if (_model.editor != _modelController.editor) {
		[self showEditor:_model.editor];
	}
}

/* Its text put in step with the model: its issues' lines found again. */
- (void)textDidChange:(NSNotification *)notification
{
	(void)notification;
	[self scheduleIssues];
}

#pragma mark Showing

/* The editor filling the tab, after its view in the chain; or why there is
 * none. */
- (void)show
{
	if (![self isViewLoaded]) {
		return;
	}
	NSView *view = [_modelController view];
	if (self.problem == nil && view != nil) {
		if ([view superview] != [self view]) {
			[view setFrame:[[self view] bounds]];
			[view setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
			[[self view] addSubview:view positioned:NSWindowBelow relativeTo:nil];
			if ([view nextResponder] != _modelController) {
				[_modelController setNextResponder:[view nextResponder]];
				[view setNextResponder:_modelController];
			}
		}
		[view setHidden:NO];
		[self.problemView setHidden:YES];
	} else {
		[view setHidden:YES];
		[self.problemLabel setStringValue:self.problem ?: @""];
		[self.problemView setHidden:NO];
	}
}

#pragma mark Issues

/* The model's issues found again a moment after it changes (a burst of
 * changes finds them once), as the designer's Issues pane does. */
- (void)scheduleIssues
{
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(findIssues) object:nil];
	[self performSelector:@selector(findIssues) withObject:nil afterDelay:0.5];
}

/* The issues as the document's diagnostics: each at the line its element
 * is written on (its id's), the model's first line when it has none; none
 * while the text is no model. */
- (void)findIssues
{
	ORMEditor *editor = _modelController.editor;
	NSMutableArray *items = [NSMutableArray array];
	_issueElements = [NSMutableDictionary dictionary];
	if (editor != nil && self.problem == nil) {
		NSString *text = [_document.textModel getValue];
		ORMCoreDataMapping *mapping = [editor.model.coreDataMappings firstObject];
		for (ORMIssue *issue in [[[ORMIssueFinder alloc] initWithModel:editor.model mapping:mapping] issues]) {
			NSInteger line = 1;
			if (issue.elementId != nil) {
				NSRange at = [text rangeOfString:[NSString stringWithFormat:@"id=\"%@\"", issue.elementId]];
				if (at.location != NSNotFound) {
					line = [_document.textModel getPositionAt:(NSInteger)at.location].line;
				}
			}
			UDDiagnosticSeverity severity = issue.severity == ORMIssueError ? UDDiagnosticSeverityError
			                              : issue.severity == ORMIssueWarning ? UDDiagnosticSeverityWarning
			                                                                  : UDDiagnosticSeverityInfo;
			NSString *message = [issue.area length] > 0 ? [NSString stringWithFormat:@"%@: %@", issue.area, issue.text] : issue.text;
			[items addObject:[[UDDiagnosticItem alloc] initWithLine:line column:0 message:message severity:severity
			                                                 source:ORM2IssueSource]];
			if (issue.elementId != nil) {
				[_issueElements setObject:issue.elementId forKey:[NSString stringWithFormat:@"%ld %@", (long)line, message]];
			}
		}
	}
	[_document.diagnosticStore setDiagnostics:items forSource:ORM2IssueSource];
}

#pragma mark The window's panes (UDEditorPanes)

- (NSArray<NSViewController *> *)inspectorViewControllers
{
	NSViewController *inspector = _modelController.inspectorController;
	return inspector != nil ? @[ inspector ] : @[];
}

/* Element's tab: Xcode's Attributes inspector's sliders, drawn on GNUstep,
   which has no SF Symbols. */
- (NSImage *)imageForInspectorViewController:(NSViewController *)viewController
{
	if (viewController != _modelController.inspectorController) {
		return nil;
	}
#ifndef GNUSTEP
	if ([NSImage respondsToSelector:@selector(imageWithSystemSymbolName:accessibilityDescription:)]) {
		return [NSImage imageWithSystemSymbolName:@"slider.horizontal.3" accessibilityDescription:viewController.title];
	}
#endif
	NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(16, 16)];
	[image lockFocus];
	[[NSColor colorWithCalibratedWhite:0.25 alpha:1] set];
	CGFloat knobs[] = { 10.5, 5.5, 8.5 };
	for (NSInteger row = 0; row < 3; row++) {
		CGFloat y = 3.5 + 4.5 * row;
		NSBezierPath *track = [NSBezierPath bezierPath];
		[track moveToPoint:NSMakePoint(1.5, y)];
		[track lineToPoint:NSMakePoint(14.5, y)];
		[track setLineWidth:1.2];
		[track setLineCapStyle:NSRoundLineCapStyle];
		[track stroke];
		[[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(knobs[row] - 1.8, y - 1.8, 3.6, 3.6)] fill];
	}
	[image unlockFocus];
	return image;
}

- (NSArray<NSViewController *> *)bottomAreaViewControllers
{
	return _modelController.lowerControllers ?: @[];
}

/* Their badges, as the designer's tab bar has them. */
- (NSImage *)imageForBottomAreaViewController:(NSViewController *)viewController
{
	NSUInteger index = [_modelController.lowerControllers indexOfObject:viewController];
	NSArray *badges = @[ @[ @"V", @0.47, @0.53, @0.64 ], @[ @"F", @0.32, @0.60, @0.53 ], @[ @"P", @0.70, @0.48, @0.32 ] ];
	if (index == NSNotFound || index >= [badges count]) {
		return nil;
	}
	NSArray *badge = [badges objectAtIndex:index];
	NSImage *image = ORMTabBadge([badge objectAtIndex:0], [[badge objectAtIndex:1] doubleValue], [[badge objectAtIndex:2] doubleValue],
	                             [[badge objectAtIndex:3] doubleValue]);
	[image setSize:NSMakeSize(16, 16)];
	return image;
}

- (NSViewController *)libraryViewController
{
	return _modelController.insertController;
}

- (void)revealDiagnostic:(UDDiagnosticItem *)diagnostic
{
	NSString *element = [_issueElements objectForKey:[NSString stringWithFormat:@"%ld %@", (long)diagnostic.line, diagnostic.message]];
	if (element != nil) {
		[_modelController showElementOrQuery:element];
	}
}

#pragma mark Actions

- (NSUndoManager *)undoManager
{
	return _model != nil ? _model.undoManager : _document.textModel.undoManager;
}

- (IBAction)undo:(id)sender
{
	(void)sender;
	[[self undoManager] undo];
}

- (IBAction)redo:(id)sender
{
	(void)sender;
	[[self undoManager] redo];
}

- (IBAction)showAsText:(id)sender
{
	(void)sender;
	[_workbench showDocumentAsText:_document];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
	SEL action = [item action];
	if (sel_isEqual(action, @selector(undo:))) {
		return [[self undoManager] canUndo];
	}
	if (sel_isEqual(action, @selector(redo:))) {
		return [[self undoManager] canRedo];
	}
	return YES;
}

@end
