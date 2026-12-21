/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import "ORM2NewFlowSheet.h"
#import "ORMFlow.h"

@interface ORM2NewFlowSheet () <NSTextFieldDelegate>
@property (nonatomic, readwrite, strong) IBOutlet NSWindow *sheet;
@property (nonatomic, readwrite, weak) IBOutlet NSPopUpButton *modelPopup;
@property (nonatomic, readwrite, weak) IBOutlet NSTextField *nameField;
@property (nonatomic, readwrite, weak) IBOutlet NSTextField *problemLabel;
@property (nonatomic, readwrite, weak) IBOutlet NSButton *createButton;
@property (nonatomic, readwrite, weak) IBOutlet NSButton *previousButton;
@end

@implementation ORM2NewFlowSheet
{
	NSArray *_nibObjects;
	NSWindow *_parent;
	void (^_done)(NSURL *, NSString *);
}

- (instancetype)initWithModelURLs:(NSArray<NSURL *> *)models inFolder:(NSURL *)folderURL model:(NSURL *)model
{
	if ((self = [super init]) == nil) {
		return nil;
	}
	NSArray *objects = nil;
	NSNib *nib = [[NSNib alloc] initWithNibNamed:@"ORM2NewFlowSheet" bundle:[NSBundle bundleForClass:[ORM2NewFlowSheet class]]];
	if (![nib instantiateWithOwner:self topLevelObjects:&objects] || _sheet == nil) {
		return nil;
	}
	_nibObjects = objects;
	NSString *folder = [[[folderURL URLByResolvingSymlinksInPath] path] stringByAppendingString:@"/"];
	[_modelPopup removeAllItems];
	for (NSURL *each in models) {
		NSString *path = [[each URLByResolvingSymlinksInPath] path];
		if (folder != nil && [path hasPrefix:folder]) {
			path = [path substringFromIndex:[folder length]];
		}
		[_modelPopup addItemWithTitle:path];
		[[_modelPopup lastItem] setRepresentedObject:each];
	}
	NSInteger chosen = model != nil ? [_modelPopup indexOfItemWithRepresentedObject:model] : -1;
	if (chosen >= 0) {
		[_modelPopup selectItemAtIndex:chosen];
	}
	[_modelPopup setEnabled:[models count] > 0];
	[self modelChosen:nil];
	return self;
}

- (void)beginSheetForWindow:(NSWindow *)window done:(void (^)(NSURL *, NSString *))done
{
	_done = [done copy];
	_parent = window;
	[_previousButton setHidden:_previous == nil];
	if (window != nil) {
		[window beginSheet:_sheet completionHandler:nil];
	} else {
		[_sheet center];
		[_sheet makeKeyAndOrderFront:nil];
	}
}

- (NSURL *)chosenModel
{
	return [[_modelPopup selectedItem] representedObject];
}

- (NSString *)chosenName
{
	return [[_nameField stringValue] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
}

- (void)checkChoice
{
	NSURL *model = [self chosenModel];
	NSString *name = [self chosenName];
	NSString *problem = @"";
	if (model == nil) {
		problem = @"This window's folder has no ORM2 model: a flow is of one, beside it.";
	} else if ([name length] == 0) {
		problem = @"The flow needs a name.";
	} else if ([name rangeOfString:@"/"].location != NSNotFound || [name hasPrefix:@"."]) {
		problem = @"A flow's name is its file's: no slash, and not starting with a dot.";
	} else {
		NSURL *file = [[ORMFlow flowNamed:name ofModelAtURL:model] URLBesideModelAtURL:model];
		if ([[NSFileManager defaultManager] fileExistsAtPath:[file path]]) {
			problem = [NSString stringWithFormat:@"%@ is already beside the model.", [file lastPathComponent]];
		}
	}
	[_problemLabel setStringValue:problem];
	[_createButton setEnabled:[problem length] == 0];
}

- (void)controlTextDidChange:(NSNotification *)notification
{
	(void)notification;
	[self checkChoice];
}

- (IBAction)modelChosen:(id)sender
{
	(void)sender;
	NSURL *model = [self chosenModel];
	if (model != nil && [[_nameField stringValue] length] == 0) {
		[_nameField setStringValue:[[model lastPathComponent] stringByDeletingPathExtension]];
	}
	[self checkChoice];
}

- (void)endWithModel:(NSURL *)model name:(NSString *)name
{
	void (^done)(NSURL *, NSString *) = _done;
	_done = nil;
	if (_parent != nil) {
		[_parent endSheet:_sheet];
	}
	[_sheet orderOut:nil];
	if (done != nil) {
		done(model, name);
	}
}

- (IBAction)create:(id)sender
{
	(void)sender;
	[self checkChoice];
	if (![_createButton isEnabled]) {
		NSBeep();
		return;
	}
	[self endWithModel:[self chosenModel] name:[self chosenName]];
}

- (IBAction)cancel:(id)sender
{
	(void)sender;
	[self endWithModel:nil name:nil];
}

- (IBAction)goPrevious:(id)sender
{
	(void)sender;
	void (^previous)(void) = _previous;
	[self endWithModel:nil name:nil];
	if (previous != nil) {
		previous();
	}
}

@end
