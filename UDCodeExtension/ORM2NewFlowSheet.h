/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/* File › New › File from Template…'s Flow options (ORM2NewFlowSheet.xib), as
 * Xcode's "Choose options for your new file": one of the folder's models and
 * the flow's name. The flow's file goes beside its model (ORMFlow's
 * -URLBesideModelAtURL:), where its Model attribute finds it. */
@interface ORM2NewFlowSheet : NSObject

/* The models to choose from, by their URLs, and the one chosen to start
 * with; nil: the first. Their titles are their paths in the folder. */
- (nullable instancetype)initWithModelURLs:(NSArray<NSURL *> *)models
                                  inFolder:(nullable NSURL *)folderURL
                                     model:(nullable NSURL *)model NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
/* done: the model and the flow's name chosen, or nils when cancelled or gone
 * back. */
- (void)beginSheetForWindow:(nullable NSWindow *)window
                       done:(void (^)(NSURL *_Nullable model, NSString *_Nullable name))done;

/* Previous (Xcode's): run after the sheet ends, to go back to the template
 * chooser; nil: no Previous. */
@property (nonatomic, copy, nullable) void (^previous)(void);

@property (nonatomic, readonly) NSWindow *sheet;
@property (nonatomic, weak, readonly) NSPopUpButton *modelPopup;
@property (nonatomic, weak, readonly) NSTextField *nameField;
@property (nonatomic, weak, readonly) NSTextField *problemLabel;
@property (nonatomic, weak, readonly) NSButton *createButton;
@property (nonatomic, weak, readonly) NSButton *previousButton;

@property (nonatomic, readonly, nullable) NSURL *chosenModel;
@property (nonatomic, readonly) NSString *chosenName;
/* Whether the model and name make a new flow, and if not why: the
 * problem label's text, Create enabled when it is empty. */
- (void)checkChoice;

- (IBAction)modelChosen:(nullable id)sender;
- (IBAction)create:(nullable id)sender;
- (IBAction)cancel:(nullable id)sender;
- (IBAction)goPrevious:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END
