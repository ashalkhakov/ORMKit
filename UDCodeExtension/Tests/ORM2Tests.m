/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
/* UDCode's ORM2 extension against UDCode's own document and text model
 * (its SDK): a model is its document's own, its undo the model's, its text
 * written when asked for, text typed in it made the model as one step; a
 * text that is no model says why. */
#import <XCTest/XCTest.h>
#import <UDCodeKit/UDCodeDocument.h>
#import <UDCodeKit/UDCommands.h>
#import <UDPieceTable/UDTextModel.h>
#import "ORM2Document.h"
#import "ORM2EditorViewController.h"
#import "ORM2FlowEditorViewController.h"
#import "ORMFlowWindowController.h"
#import "ORMFlowCanvasView.h"
#import "ORM2Extension.h"
#import "ORM2NewFlowSheet.h"
#import "ORMFlow.h"
#import "ORM2TextDiff.h"
#import "ORMModelViewController.h"

@interface ORM2Tests : XCTestCase
@end

/* A workbench that shows a model's URL in a tab of its own, as UDCode
 * does: a flow's screen opened in the model. */
@interface ORM2ShowingWorkbench : NSObject
@property (nonatomic, strong) ORM2EditorViewController *shown;
@end

@implementation ORM2ShowingWorkbench

- (void)showURL:(NSURL *)url
{
	ORM2Document *model = [[ORM2Document alloc] initWithURL:url fileSystemProvider:nil problem:NULL];
	UDCodeDocument *document = [[UDCodeDocument alloc] initWithCustomDocument:model URL:url fileSystemProvider:nil languageMode:nil];
	self.shown = [[ORM2EditorViewController alloc] initWithDocument:document workbench:nil];
	[self.shown view];
}

@end

/* A window that notes the untitled documents it is asked to open. */
@interface ORM2UntitledWorkbench : NSObject
@property (nonatomic, strong) NSMutableArray<NSArray<NSString *> *> *untitled;
@end

@implementation ORM2UntitledWorkbench

- (void)openUntitledDocumentWithText:(NSString *)text languageMode:(NSString *)identifier
{
	if (!_untitled) {
		_untitled = [NSMutableArray array];
	}
	[_untitled addObject:@[ text, identifier ]];
}

@end

/* A window on a folder, whose New Flow options are run: the URLs it is
 * asked to show. */
@interface ORM2FolderProject : NSObject
@property (nonatomic, copy) NSURL *folderURL;
@end

@implementation ORM2FolderProject
@end

@interface ORM2FolderWorkbench : NSObject
@property (nonatomic, strong) ORM2FolderProject *project;
@property (nonatomic, strong) NSMutableArray<NSURL *> *shown;
@end

@implementation ORM2FolderWorkbench

- (NSWindow *)window
{
	return nil;
}

- (id)selectedDocument
{
	return nil;
}

- (void)showURL:(NSURL *)url
{
	if (!_shown) {
		_shown = [NSMutableArray array];
	}
	[_shown addObject:url];
}

@end

@implementation ORM2Tests
{
	UDCodeDocument *_document;
	ORM2Document *_model;
	NSString *_path;
	ORM2EditorViewController *_tab;
	NSWindow *_window;
	NSUInteger _edits;
}

- (void)setUp
{
	[super setUp];
	[NSApplication sharedApplication];
}

- (void)tearDown
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	if (_path != nil) {
		[[NSFileManager defaultManager] removeItemAtPath:_path error:NULL];
	}
	[super tearDown];
}

- (NSString *)fixture:(NSString *)name
{
	NSString *here = [[NSString stringWithUTF8String:__FILE__] stringByDeletingLastPathComponent];
	/* gnustep-make compiles from the bundle's directory, and __FILE__ is
	 * then relative to it. */
	if (![here isAbsolutePath]) {
		here = [[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:here];
	}
	NSString *path = [[[[here stringByDeletingLastPathComponent] stringByDeletingLastPathComponent]
		stringByAppendingPathComponent:@"ORMKitTests/Fixtures"] stringByAppendingPathComponent:name];
	return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
}

- (void)countEdit:(NSNotification *)notification
{
	(void)notification;
	_edits++;
}

/* The tab over a document of a file of the text, opened as UDCode opens
 * it (its model, else its text), its view loaded in a window as UDCode's
 * tab would have it. */
- (void)openText:(NSString *)text
{
	_path = [NSTemporaryDirectory() stringByAppendingPathComponent:[[[NSProcessInfo processInfo] globallyUniqueString]
	                                                                   stringByAppendingPathExtension:@"orm"]];
	[text writeToFile:_path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
	NSURL *url = [NSURL fileURLWithPath:_path];
	_model = (ORM2Document *)[[[ORM2Extension alloc] init] workbench:nil openCustomDocumentAtURL:url fileSystemProvider:nil
	                                                           error:NULL];
	_document = _model != nil ? [[UDCodeDocument alloc] initWithCustomDocument:_model URL:url fileSystemProvider:nil languageMode:nil]
	                          : [[UDCodeDocument alloc] initWithText:text fileURL:url languageMode:nil];
	_tab = [[ORM2EditorViewController alloc] initWithDocument:_document workbench:nil];
	_window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1100, 700)
	                                      styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
	[_window setReleasedWhenClosed:NO];
	[[_tab view] setFrame:[[_window contentView] bounds]];
	[[_window contentView] addSubview:[_tab view]];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(countEdit:)
	                                             name:UDTextModelDidChangeNotification object:_document.textModel];
}

- (void)testAModelOpensInTheEditor
{
	NSString *text = [self fixture:@"StockMate.orm"];
	XCTAssertNotNil(text);
	[self openText:text];
	XCTAssertNil(_tab.problem);
	XCTAssertNotNil(_tab.modelController);
	XCTAssertNotNil([_tab.modelController.editor.model objectTypeNamed:@"Product"]);
	XCTAssertEqualObjects([[_tab.modelController view] superview], [_tab view]);
	XCTAssertEqual(_tab.modelController.editor, _model.editor);
	XCTAssertFalse(_model.isEdited);
	XCTAssertEqual(_edits, (NSUInteger)0, @"nothing written to the text");
	/* Its text, unchanged, is the file's. */
	XCTAssertEqualObjects([_model textOfDocument], text);
}

- (void)testAChangeIsAStepOfTheModelsUndo
{
	NSString *text = [self fixture:@"StockMate.orm"];
	[self openText:text];
	ORMEditor *editor = _model.editor;
	NSString *diagram = [[editor.model.diagrams firstObject] identifier];
	NSString *reason = nil;
	NSString *added = [editor.objectTypeEditor addEntityTypeNamed:@"Courier" referenceMode:@"id" kind:ORMReferenceModePopular
	                                                    onDiagram:diagram at:NSMakePoint(40, 40) reason:&reason];
	XCTAssertNotNil(added, @"%@", reason);
	XCTAssertTrue(_model.isEdited);
	XCTAssertTrue([_tab validateMenuItem:[[NSMenuItem alloc] initWithTitle:@"" action:@selector(undo:) keyEquivalent:@""]]);
	NSString *changed = [_model textOfDocument];
	XCTAssertTrue([changed rangeOfString:@"Name=\"Courier\""].location != NSNotFound);

	[_tab undo:nil];
	XCTAssertEqual(_model.editor, editor, @"the same model, its objects put back, not read again");
	XCTAssertNil([editor.model objectTypeNamed:@"Courier"]);
	XCTAssertNotNil([editor.model objectTypeNamed:@"Product"]);
	XCTAssertFalse(_model.isEdited, @"undone back to as saved");
	XCTAssertEqualObjects([_model textOfDocument], text);

	[_tab redo:nil];
	XCTAssertNotNil([editor.model objectTypeNamed:@"Courier"]);
	XCTAssertTrue(_model.isEdited);
	XCTAssertEqualObjects([_model textOfDocument], changed);

	NSError *error = nil;
	XCTAssertTrue([_model saveCustomDocument:&error], @"%@", error);
	XCTAssertFalse(_model.isEdited);
	XCTAssertEqualObjects([NSString stringWithContentsOfFile:_path encoding:NSUTF8StringEncoding error:NULL], changed);
	[_tab undo:nil];
	XCTAssertTrue(_model.isEdited, @"undone past the save");
}

/* Text typed in its text tab is made its model: one step, undone back to
 * the model before; text that is no model is refused, and why. */
- (void)testTextTypedIsMadeTheModelAsOneStep
{
	[self openText:[self fixture:@"StockMate.orm"]];
	ORMEditor *before = _model.editor;
	NSString *diagram = _tab.modelController.canvas.diagramId;
	NSString *text = [_model textOfDocument];
	NSRange name = [text rangeOfString:@"Name=\"Product\""];
	XCTAssertTrue(name.location != NSNotFound);
	NSString *typed = [text stringByReplacingCharactersInRange:name withString:@"Name=\"Item\""];
	NSError *error = nil;
	XCTAssertTrue([_model applyText:typed error:&error], @"%@", error);
	XCTAssertNotEqual(_model.editor, before);
	XCTAssertEqual(_tab.modelController.editor, _model.editor, @"the tab shows it");
	XCTAssertEqualObjects(_tab.modelController.canvas.diagramId, diagram, @"on the same diagram");
	XCTAssertNotNil([_model.editor.model objectTypeNamed:@"Item"]);
	XCTAssertTrue(_model.isEdited);
	[_model.undoManager undo];
	XCTAssertEqual(_model.editor, before);
	XCTAssertEqual(_tab.modelController.editor, before);
	XCTAssertFalse(_model.isEdited);

	XCTAssertFalse([_model applyText:@"<nothing" error:&error]);
	XCTAssertTrue([error.localizedDescription hasPrefix:@"This is not an ORM model that can be shown"], @"%@", error);
	XCTAssertEqual(_model.editor, before);
}

/* Old with each change applied, last first (their offsets are old's). */
static NSString *
ORM2Applied(NSString *old, NSArray<ORM2TextChange *> *changes)
{
	NSMutableString *text = [old mutableCopy];
	for (ORM2TextChange *change in [changes reverseObjectEnumerator]) {
		[text replaceCharactersInRange:NSMakeRange(change.offset, change.length) withString:change.text];
	}
	return text;
}

- (void)testTheLineDiffChangesOnlyWhatDiffers
{
	NSString *old = @"a\r\nb\r\nc\r\nd\r\ne\r\nf\r\ng\r\n";
	NSArray *same = ORM2LineChanges(old, old);
	XCTAssertEqual([same count], (NSUInteger)0);
	/* Two runs apart: b changed, a line after e added. */
	NSString *new = @"a\r\nB\r\nc\r\nd\r\ne\r\nx\r\nf\r\ng\r\n";
	NSArray *changes = ORM2LineChanges(old, new);
	XCTAssertEqual([changes count], (NSUInteger)2);
	ORM2TextChange *first = [changes firstObject], *last = [changes lastObject];
	XCTAssertEqual(first.offset, (NSUInteger)3);
	XCTAssertEqualObjects(first.text, @"B\r\n");
	XCTAssertEqual(last.length, (NSUInteger)0);
	XCTAssertEqualObjects(last.text, @"x\r\n");
	XCTAssertEqualObjects(ORM2Applied(old, changes), new);
	/* Lines dropped, at the start and the end, and no final line ending. */
	for (NSString *other in @[ @"c\r\nd\r\ne\r\nf\r\ng\r\n", @"a\r\nb\r\nc", @"", @"z", @"a\r\nb\r\nc\r\nd\r\ne\r\nf\r\ng\r\nh" ]) {
		XCTAssertEqualObjects(ORM2Applied(old, ORM2LineChanges(old, other)), other);
		XCTAssertEqualObjects(ORM2Applied(other, ORM2LineChanges(other, old)), old);
	}
}

- (void)testATextThatIsNoModelSaysWhy
{
	[self openText:@"<not a model/>"];
	XCTAssertNil(_model, @"opened as text");
	XCTAssertNil(_tab.modelController);
	XCTAssertTrue([_tab.problem hasPrefix:@"This is not an ORM model that can be shown"], @"%@", _tab.problem);
}

/* The editor's parts are UDCode's panes': the tab has the diagram and the
 * Document Outline; the inspector, the panes under the diagram and the
 * Insert palette are the window's to place (UDEditorPanes). */
- (void)testItsPartsAreTheWindowsPanes
{
	[self openText:[self fixture:@"StockMate.orm"]];
	ORMModelViewController *editor = _tab.modelController;
	XCTAssertTrue(editor.hosted);
	NSArray *inspectors = [_tab inspectorViewControllers];
	XCTAssertEqual([inspectors count], (NSUInteger)1);
	XCTAssertEqualObjects([[inspectors firstObject] title], @"Element");
	XCTAssertFalse([[[inspectors firstObject] view] isDescendantOf:[_tab view]], @"not in the tab");
	XCTAssertTrue([editor.inspector isDescendantOf:[[inspectors firstObject] view]]);
	NSArray *titles = [[_tab bottomAreaViewControllers] valueForKey:@"title"];
	NSArray *expected = @[ @"Verbalization", @"Fact Entry", @"Population" ];
	XCTAssertEqualObjects(titles, expected);
	XCTAssertTrue([editor.verbalization isDescendantOf:[[[_tab bottomAreaViewControllers] firstObject] view]]);
	XCTAssertNotNil([_tab imageForBottomAreaViewController:[[_tab bottomAreaViewControllers] firstObject]]);
	XCTAssertNotNil([_tab libraryViewController]);
	XCTAssertTrue([editor.canvas isDescendantOf:[_tab view]], @"the diagram is the tab's");

	/* New Fact Type… asks for the Fact Entry pane. */
	__block NSViewController *asked = nil;
	editor.showLowerHandler = ^(NSViewController *pane) {
		asked = pane;
	};
	[editor focusFactEditor:nil];
	XCTAssertEqual(asked, [[_tab bottomAreaViewControllers] objectAtIndex:1]);
}

/* The model's issues are the document's diagnostics, each at its
 * element's line; one chosen selects its element. */
- (void)testItsIssuesAreTheDocumentsDiagnostics
{
	/* A model with an entity type that has no reference scheme: an error. */
	[self openText:[self fixture:@"StockMate.orm"]];
	/* Its text shown, as a text tab shows it, where UDCodeKit keeps it
	 * only then. */
	SEL showing = NSSelectorFromString(@"beginShowingText");
	if ([_document respondsToSelector:showing]) {
		((void (*)(id, SEL))[_document methodForSelector:showing])(_document, showing);
	}
	ORMEditor *editor = _tab.modelController.editor;
	NSString *diagram = [[editor.model.diagrams firstObject] identifier];
	NSString *added = [editor.objectTypeEditor addEntityTypeNamed:@"Orphan" referenceMode:nil kind:ORMReferenceModeNone
	                                                    onDiagram:diagram at:NSMakePoint(40, 40) reason:NULL];
	XCTAssertNotNil(added);
	/* Found a moment after the change (half a second): waited for, up to
	 * five, as a loaded machine (CI's aarch64) takes longer. */
	UDDiagnosticItem *orphan = nil;
	for (NSDate *until = [NSDate dateWithTimeIntervalSinceNow:5]; orphan == nil && [until timeIntervalSinceNow] > 0;) {
		[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
		for (UDDiagnosticItem *item in _document.diagnosticStore.allDiagnostics) {
			if ([item.message rangeOfString:@"Orphan"].location != NSNotFound) {
				orphan = item;
			}
		}
	}
	XCTAssertNotNil(orphan, @"%@", [_document.diagnosticStore.allDiagnostics valueForKey:@"message"]);
	NSString *line = [_document.textModel getLineContent:orphan.line];
	XCTAssertTrue([line rangeOfString:added].location != NSNotFound, @"at its element's line: %@", line);
	[_tab.modelController.canvas clearSelection];
	[_tab revealDiagnostic:orphan];
	XCTAssertEqualObjects(_tab.modelController.inspector.elementId, added);
}

/* A flow's tab (ORM2FlowEditor.xib): the Fleet sample's flow, its model
 * read from beside it, in the flow designer's view, connected; a screen
 * renamed there is one edit of the text, which its undo takes back; a text
 * that is no flow says why. */
- (void)testAFlowOpensInItsTab
{
	NSString *here = [[NSString stringWithUTF8String:__FILE__] stringByDeletingLastPathComponent];
	if (![here isAbsolutePath]) {
		here = [[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:here];
	}
	NSString *path = [[[here stringByDeletingLastPathComponent] stringByDeletingLastPathComponent]
		stringByAppendingPathComponent:@"Samples/Fleet.flow"];
	NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
	XCTAssertNotNil(text, @"%@", path);
	UDCodeDocument *document = [[UDCodeDocument alloc] initWithText:text fileURL:[NSURL fileURLWithPath:path] languageMode:nil];
	ORM2FlowEditorViewController *tab = [[ORM2FlowEditorViewController alloc] initWithDocument:document workbench:nil];
	XCTAssertNil(tab.problem, @"%@", tab.problem);
	NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1200, 760)
	                                               styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
	[window setReleasedWhenClosed:NO];
	[[tab view] setFrame:[[window contentView] bounds]];
	[[window contentView] addSubview:[tab view]];
	ORMFlowWindowController *designer = tab.flowController;
	XCTAssertNotNil(designer);
	for (NSString *outlet in @[ @"canvas", @"palette", @"problems", @"inspector", @"gives" ]) {
		XCTAssertNotNil([designer valueForKey:outlet], @"%@ connected", outlet);
	}
	XCTAssertTrue([designer.canvas isDescendantOf:[tab view]], @"the designer's view is the tab's");
	/* Its inspector a tab of the window's inspector, not a pane of the tab. */
	NSArray *inspectors = [tab inspectorViewControllers];
	XCTAssertEqual([inspectors count], 1u);
	XCTAssertTrue([designer.inspector isDescendantOf:[[inspectors firstObject] view]]);
	XCTAssertFalse([designer.inspector isDescendantOf:[tab view]]);
	XCTAssertNotNil([tab imageForInspectorViewController:[inspectors firstObject]]);
	XCTAssertNotNil(designer.openQueryHandler, @"a screen's form opens in the model's tab");
	/* Opened: the model's tab, its Conceptual Queries window, the form chosen. */
	ORM2ShowingWorkbench *workbench = [[ORM2ShowingWorkbench alloc] init];
	ORM2FlowEditorViewController *opening = [[ORM2FlowEditorViewController alloc] initWithDocument:document
	                                                                                      workbench:(id<UDWorkbench>)workbench];
	[opening view];
	NSString *formId = [opening.flowController.editor.flow screenWithId:@"RecordFillUp"].formId;
	[opening.flowController.canvas selectScreen:@"RecordFillUp"];
	[opening.flowController openScreen:nil];
	XCTAssertNotNil(workbench.shown, @"the model shown");
	NSWindowController *queries = [workbench.shown.modelController valueForKey:@"queryController"];
	XCTAssertTrue([[queries window] isVisible], @"its Conceptual Queries window");
	XCTAssertEqualObjects([queries valueForKey:@"queryId"], formId, @"the form chosen in it");
	[[queries window] close];
	XCTAssertFalse([[designer window] isVisible], @"its own window never shown");
	XCTAssertEqual([designer.editor.flow.screens count], 6u);
	XCTAssertEqual([designer.palette numberOfRows], 6, @"the model's five forms and its list");
	XCTAssertEqual([designer.problems numberOfRows], 0);

	[designer.editor renameScreen:@"Vehicles" to:@"Vans"];
	XCTAssertTrue([[document.textModel getValue] rangeOfString:@"Name=\"Vans\""].location != NSNotFound, @"written to the text");
	XCTAssertTrue(document.textModel.undoManager.canUndo);
	[document.textModel.undoManager undo];
	XCTAssertEqualObjects([document.textModel getValue], text, @"undone as the text");
	XCTAssertEqualObjects([designer.editor.flow screenWithId:@"Vehicles"].name, @"Vehicles", @"and read again");

	/* What is wrong of it: the document's diagnostics, at its screen's
	 * line, not a table in the tab; choosing one chooses its screen. */
	XCTAssertTrue([[designer.problems enclosingScrollView] isHidden], @"the Issues navigator's, not the tab's");
	NSUInteger flowIssues = 0;
	for (UDDiagnosticItem *item in document.diagnosticStore.allDiagnostics) {
		flowIssues += [item.source isEqualToString:@"ormflow"] ? 1 : 0;
	}
	XCTAssertEqual(flowIssues, 0u, @"the sample holds");
	NSUInteger index = [designer.editor.flow.transitions count];
	XCTAssertNotNil([designer.editor addTransitionFrom:@"RecordFillUp" to:@"Vehicles"]);
	[designer.editor setOn:ORMFlowOnRowChosen control:nil ofTransition:index];
	UDDiagnosticItem *rowless = nil;
	for (UDDiagnosticItem *item in document.diagnosticStore.allDiagnostics) {
		if ([item.message rangeOfString:@"a form has no rows to choose"].location != NSNotFound) {
			rowless = item;
		}
	}
	XCTAssertNotNil(rowless, @"%@", [document.diagnosticStore.allDiagnostics valueForKey:@"message"]);
	XCTAssertTrue([[document.textModel getLineContent:rowless.line] rangeOfString:@"id=\"RecordFillUp\""].location != NSNotFound,
	              @"at its screen's line");
	designer.canvas.selection = [NSSet set];
	[tab revealDiagnostic:rowless];
	XCTAssertEqualObjects(designer.canvas.selection, [NSSet setWithObject:[ORMFlowCanvasView itemOfScreen:@"RecordFillUp"]]);

	UDCodeDocument *broken = [[UDCodeDocument alloc] initWithText:@"<nothing" fileURL:nil languageMode:nil];
	ORM2FlowEditorViewController *none = [[ORM2FlowEditorViewController alloc] initWithDocument:broken workbench:nil];
	XCTAssertTrue([none.problem hasPrefix:@"This is not a flow that can be shown"], @"%@", none.problem);
	[window close];
}

/* The Editor menu's items and Undo reach the tab, and its editor, from
 * the canvas. */
- (void)testTheTabIsInTheChain
{
	[self openText:[self fixture:@"StockMate.orm"]];
	BOOL editor = NO, tab = NO;
	for (NSResponder *responder = _tab.modelController.canvas; responder != nil; responder = [responder nextResponder]) {
		editor = editor || responder == _tab.modelController;
		tab = tab || responder == _tab;
	}
	XCTAssertTrue(editor);
	XCTAssertTrue(tab);
	NSArray *titles = [[[[ORM2Extension alloc] init] editorMenuItemsForWorkbench:nil] valueForKey:@"title"];
	NSArray *expected = @[ @"Model", @"Diagram", @"Core Data", @"Query" ];
	XCTAssertEqualObjects(titles, expected);
}

/* File › New › File from Template…'s ORM2 Model: its command in the
 * file/newFile menu (LanguageInfo.plist), registered as the extension loads;
 * run, a new model, untitled, in the window. */
- (void)testNewModelIsInFileNewsMenu
{
	NSString *path = [[NSBundle bundleForClass:[ORM2Extension class]] pathForResource:@"LanguageInfo" ofType:@"plist"];
	NSDictionary *contributes = [NSDictionary dictionaryWithContentsOfFile:path][@"contributes"];
	XCTAssertNotNil(contributes, @"%@", path);
	UDCommandRegistry *commands = [[UDCommandRegistry alloc] init];
	[commands addContributions:contributes source:@"ORM2"];
	NSArray<UDMenuEntry *> *entries = [commands entriesOfMenu:UDMenuNewFile];
	XCTAssertEqualObjects([entries valueForKey:@"command"], (@[ ORM2NewModelCommand, ORM2NewFlowCommand ]));
	XCTAssertEqualObjects([entries valueForKey:@"title"], (@[ @"ORM2 Model", @"ORM2 Flow" ]));
	XCTAssertEqualObjects([entries valueForKey:@"group"], (@[ @"ORM2", @"ORM2" ]));

	[[[ORM2Extension alloc] init] extensionDidLoad:[NSBundle bundleForClass:[ORM2Extension class]]];
	ORM2UntitledWorkbench *workbench = [[ORM2UntitledWorkbench alloc] init];
	[[UDCommandRegistry sharedRegistry] executeCommand:ORM2NewModelCommand workbench:(id<UDWorkbench>)workbench arguments:@[]];
	XCTAssertEqual(workbench.untitled.count, 1u);
	XCTAssertEqualObjects(workbench.untitled.firstObject.lastObject, @"orm");
	NSString *problem = nil;
	NSData *data = [workbench.untitled.firstObject.firstObject dataUsingEncoding:NSUTF8StringEncoding];
	XCTAssertNotNil([ORM2Document editorOfData:data undoManager:nil problem:&problem], @"%@", problem);
}

/* A folder with Fleet.orm and its Fleet.flow, and another model in a
 * folder of its own. */
- (NSURL *)flowFolder
{
	NSURL *folder = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]] isDirectory:YES];
	NSFileManager *files = [NSFileManager defaultManager];
	NSString *here = [[NSString stringWithUTF8String:__FILE__] stringByDeletingLastPathComponent];
	if (![here isAbsolutePath]) {
		here = [[files currentDirectoryPath] stringByAppendingPathComponent:here];
	}
	NSString *samples = [[[here stringByDeletingLastPathComponent] stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"Samples"];
	XCTAssertTrue([files createDirectoryAtURL:[folder URLByAppendingPathComponent:@"More"] withIntermediateDirectories:YES attributes:nil error:NULL]);
	XCTAssertTrue([files copyItemAtPath:[samples stringByAppendingPathComponent:@"Fleet.orm"] toPath:[[folder path] stringByAppendingPathComponent:@"Fleet.orm"] error:NULL]);
	XCTAssertTrue([files copyItemAtPath:[samples stringByAppendingPathComponent:@"Fleet.flow"] toPath:[[folder path] stringByAppendingPathComponent:@"Fleet.flow"] error:NULL]);
	XCTAssertTrue([files copyItemAtPath:[samples stringByAppendingPathComponent:@"Company.orm"] toPath:[[folder path] stringByAppendingPathComponent:@"More/Company.orm"] error:NULL]);
	return folder;
}

/* File › New › File from Template…'s ORM2 Flow: its options list the
 * folder's models by their paths in it, the name a flow's file beside the
 * model already has refused; Create writes the flow, of the model, beside
 * it and shows it. */
- (void)testNewFlowIsWrittenBesideItsModel
{
	NSURL *folder = [self flowFolder];
	ORM2FolderWorkbench *workbench = [[ORM2FolderWorkbench alloc] init];
	workbench.project = [[ORM2FolderProject alloc] init];
	workbench.project.folderURL = folder;
	ORM2Extension *extension = [[ORM2Extension alloc] init];
	[extension extensionDidLoad:[NSBundle bundleForClass:[ORM2Extension class]]];

	ORM2NewFlowSheet *sheet = [extension newFlowInWorkbench:(id<UDWorkbench>)workbench];
	XCTAssertNotNil(sheet);
	XCTAssertEqualObjects([sheet.modelPopup itemTitles], (@[ @"Fleet.orm", @"More/Company.orm" ]));
	XCTAssertEqualObjects([sheet.nameField stringValue], @"Fleet");
	XCTAssertFalse([sheet.createButton isEnabled]);
	XCTAssertEqualObjects([sheet.problemLabel stringValue], @"Fleet.flow is already beside the model.");

	[sheet.modelPopup selectItemAtIndex:1];
	[sheet modelChosen:nil];
	[sheet.nameField setStringValue:@"Staff"];
	[sheet checkChoice];
	XCTAssertTrue([sheet.createButton isEnabled], @"%@", [sheet.problemLabel stringValue]);
	[sheet create:nil];

	NSURL *written = [folder URLByAppendingPathComponent:@"More/Staff.flow"];
	XCTAssertEqual(workbench.shown.count, 1u);
	XCTAssertEqualObjects([[workbench.shown.firstObject URLByResolvingSymlinksInPath] path], [[written URLByResolvingSymlinksInPath] path]);
	NSError *error = nil;
	ORMFlow *flow = [ORMFlow flowWithContentsOfURL:written error:&error];
	XCTAssertNotNil(flow, @"%@", error);
	XCTAssertEqualObjects(flow.name, @"Staff");
	XCTAssertEqualObjects(flow.modelPath, @"Company.orm");
	[[NSFileManager defaultManager] removeItemAtURL:folder error:NULL];
}

/* A window whose folder has no model: nothing to make a flow of, said. */
- (void)testNewFlowNeedsAModel
{
	ORM2NewFlowSheet *sheet = [[ORM2NewFlowSheet alloc] initWithModelURLs:@[] inFolder:nil model:nil];
	XCTAssertFalse([sheet.modelPopup isEnabled]);
	XCTAssertFalse([sheet.createButton isEnabled]);
	XCTAssertTrue([[sheet.problemLabel stringValue] length] > 0);
}

/* The Flow options' Previous: the sheet ends, and the template chooser
 * comes back with ORM2 Flow selected. */
- (void)testNewFlowOptionsGoBackToTheChooser
{
	__block id ranFor = nil;
	__block NSArray *ranWith = nil;
	ORM2NewFlowSheet *plain = [[ORM2NewFlowSheet alloc] initWithModelURLs:@[] inFolder:nil model:nil];
	[plain beginSheetForWindow:nil done:^(NSURL *model, NSString *name) {}];
	XCTAssertTrue([[plain previousButton] isHidden]);
	[plain cancel:nil];

	[[UDCommandRegistry sharedRegistry] registerCommand:UDCommandShowNewFileEntries
	                                            handler:^id(id<UDWorkbench> workbench, NSArray *arguments) {
		ranFor = workbench;
		ranWith = arguments;
		return nil;
	}];
	ORM2FolderWorkbench *workbench = [[ORM2FolderWorkbench alloc] init];
	ORM2Extension *extension = [[ORM2Extension alloc] init];
	[extension extensionDidLoad:[NSBundle bundleForClass:[ORM2Extension class]]];
	ORM2NewFlowSheet *sheet = [extension newFlowInWorkbench:(id<UDWorkbench>)workbench];
	XCTAssertFalse([[sheet previousButton] isHidden]);
	XCTAssertEqualObjects([[sheet previousButton] title], @"Previous");
	[sheet goPrevious:nil];
	XCTAssertFalse([[sheet sheet] isVisible]);
	NSDate *until = [NSDate dateWithTimeIntervalSinceNow:5];
	while (ranWith == nil && [until timeIntervalSinceNow] > 0) {
		[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
	}
	XCTAssertEqual(ranFor, workbench);
	XCTAssertEqualObjects(ranWith, @[ ORM2NewFlowCommand ]);
	XCTAssertEqual(workbench.shown.count, 0u);
}

@end
