/* Copyright (c) 2026 the ORMKit contributors. LGPL 2.1. */
#import <AppKit/AppKit.h>
#import <UDCodeKit/UDExtension.h>

@class ORM2NewFlowSheet;
@protocol UDWorkbench;

/* UDCode's ORM2 extension (docs/UDCODE.md): NORMA's .orm models, edited in
 * UDCode with ORMDesigner's editor (ORMDesignerKit), in a tab of their own,
 * as part of a project. A model is its document's own (ORM2Document):
 * undo puts back the model's objects, saving and the tab's dot are the
 * model's, and a tab of its text shows it as XML (its grammar is the XML
 * mode's), written when it is asked for. The editor's menus (Model,
 * Diagram, Core Data, Query) are in UDCode's Editor menu. */
@interface ORM2Extension : NSObject <UDExtension>

/* A new model's text, as NORMA starts one (one diagram): what File › New ›
 * File from Template…'s ORM2 Model (ORM2NewModelCommand) opens untitled. */
+ (NSString *)blankModelText;

/* File › New › File from Template…'s ORM2 Flow (ORM2NewFlowCommand): its
 * options (ORM2NewFlowSheet), one of the window's folder's models and the
 * flow's name; Create writes the new flow beside the model and opens it. */
- (ORM2NewFlowSheet *)newFlowInWorkbench:(id<UDWorkbench>)workbench;

@end

/* "orm.newModel" (LanguageInfo.plist's contributes). */
extern NSString *const ORM2NewModelCommand;
/* "orm.newFlow" (LanguageInfo.plist's contributes). */
extern NSString *const ORM2NewFlowCommand;
