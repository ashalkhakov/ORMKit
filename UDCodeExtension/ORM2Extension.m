/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORM2Extension.h"
#import <UDCodeKit/UDCodeDocument.h>
#import <UDCodeKit/UDLanguageMode.h>
#import "ORM2Document.h"
#import "ORM2EditorViewController.h"
#import "ORM2FlowEditorViewController.h"
#import "ORM2NewFlowSheet.h"
#import "ORMFlow.h"
#import "ORMModelViewController.h"
#import "ORMEditor.h"
#import <UDCodeKit/UDCommands.h>
#import <UDCodeKit/UDWorkbench.h>
#import <UDCodeKit/UDProject.h>

NSString *const ORM2NewModelCommand = @"orm.newModel";
NSString *const ORM2NewFlowCommand = @"orm.newFlow";

@implementation ORM2Extension
{
	/* The Flow options showing, kept while they are. */
	ORM2NewFlowSheet *_newFlowSheet;
}

+ (NSString *)blankModelText
{
	ORMEditor *editor = [[ORMEditor alloc] initWithDocument:[ORMEditor newDocumentNamed:@"Untitled"] undoManager:nil];
	return [[NSString alloc] initWithData:[editor dataForSaving] encoding:NSUTF8StringEncoding];
}

- (void)extensionDidLoad:(NSBundle *)bundle
{
	(void)bundle;
	/* ORM2 Model: a new model, untitled, in the window's editor. */
	[[UDCommandRegistry sharedRegistry] registerCommand:ORM2NewModelCommand
	                                            handler:^id(id<UDWorkbench> workbench, NSArray *arguments) {
		(void)arguments;
		[workbench openUntitledDocumentWithText:[ORM2Extension blankModelText] languageMode:@"orm"];
		return nil;
	}];
	__weak ORM2Extension *weakSelf = self;
	[[UDCommandRegistry sharedRegistry] registerCommand:ORM2NewFlowCommand
	                                            handler:^id(id<UDWorkbench> workbench, NSArray *arguments) {
		(void)arguments;
		[weakSelf newFlowInWorkbench:workbench];
		return nil;
	}];
}

- (ORM2NewFlowSheet *)newFlowInWorkbench:(id<UDWorkbench>)workbench
{
	NSURL *folder = [[workbench project] folderURL];
	NSArray<NSURL *> *models = folder != nil ? [ORM2Document modelURLsInFolder:folder] : @[];
	NSURL *open = [[workbench selectedDocument] fileURL];
	NSURL *model = [[open pathExtension] caseInsensitiveCompare:@"orm"] == NSOrderedSame ? open : nil;
	ORM2NewFlowSheet *sheet = [[ORM2NewFlowSheet alloc] initWithModelURLs:models inFolder:folder model:model];
	__weak ORM2Extension *weakSelf = self;
	__weak id<UDWorkbench> weakWorkbench = workbench;
	_newFlowSheet = sheet;
	[sheet setPrevious:^{
		dispatch_async(dispatch_get_main_queue(), ^{
			[[UDCommandRegistry sharedRegistry] executeCommand:UDCommandShowNewFileEntries
			                                         workbench:weakWorkbench
			                                         arguments:@[ ORM2NewFlowCommand ]];
		});
	}];
	[sheet beginSheetForWindow:[workbench window] done:^(NSURL *chosen, NSString *name) {
		ORM2Extension *strongSelf = weakSelf;
		if (chosen != nil) {
			ORMFlow *flow = [ORMFlow flowNamed:name ofModelAtURL:chosen];
			NSURL *file = [flow URLBesideModelAtURL:chosen];
			NSError *error = nil;
			if ([[flow XMLData] writeToURL:file options:NSDataWritingWithoutOverwriting error:&error]) {
				[weakWorkbench showURL:file];
			} else if ([weakWorkbench window] != nil) {
				[[NSAlert alertWithError:error] beginSheetModalForWindow:[weakWorkbench window] completionHandler:nil];
			}
		}
		if (strongSelf != nil) {
			strongSelf->_newFlowSheet = nil;
		}
	}];
	return sheet;
}

- (void)extensionWillUnload:(NSBundle *)bundle
{
	(void)bundle;
}

/* The mode's grammar is the XML mode's (LanguageInfo.plist's grammarOf). */
- (const void *)languageFuncForIdentifier:(NSString *)identifier
{
	(void)identifier;
	return NULL;
}

/* An .orm file's model; nil, its text, when it is no model (its tab says
 * why). */
- (id<UDCustomDocument>)workbench:(id<UDWorkbench>)workbench
          openCustomDocumentAtURL:(NSURL *)url
               fileSystemProvider:(id<UDFileSystemProvider>)provider
                            error:(NSError *__autoreleasing *)outError
{
	(void)workbench;
	(void)outError;
	if ([[url pathExtension] caseInsensitiveCompare:@"orm"] != NSOrderedSame) {
		return nil;
	}
	return [[ORM2Document alloc] initWithURL:url fileSystemProvider:provider problem:NULL];
}

- (NSViewController *)workbench:(id<UDWorkbench>)workbench editorForDocument:(UDCodeDocument *)document
{
	NSString *mode = document.languageMode.identifier;
	if ([mode isEqualToString:@"ormflow"]) {
		return [[ORM2FlowEditorViewController alloc] initWithDocument:document workbench:workbench];
	}
	if (![mode isEqualToString:@"orm"] && ![document.customDocument isKindOfClass:[ORM2Document class]]) {
		return nil;
	}
	return [[ORM2EditorViewController alloc] initWithDocument:document workbench:workbench];
}

/* ORMDesignerKit's menus, as ORMDesigner's menu bar has them: their items
 * go to the first responder, which in an ORM2 tab is its editor; elsewhere
 * nothing takes them, and they are dimmed. */
- (NSArray<NSMenuItem *> *)editorMenuItemsForWorkbench:(id<UDWorkbench>)workbench
{
	(void)workbench;
	return [ORMModelViewController modelMenuItems];
}

@end
