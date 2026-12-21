# ORM2 in UDCode

ORMKit ships a [UDCode](https://github.com/ashalkhakov/UDCodeKit) extension,
ORM2, which lets you edit NORMA's `.orm` models inside UDCode as part of a
project. The editor is ORMDesigner's (ORMDesignerKit), with the diagram,
inspector, model browser, Insert palette, Search, Issues, verbalization,
fact entry, populations, and the Queries and Core Data windows. ORMDesigner
remains its own app, built on the same framework.

## Installing it

Each ORMKit release attaches a package for each platform:

| UDCode on | Package |
|---|---|
| macOS, Apple silicon | `orm2-<version>-darwin-arm64.udcx` |
| macOS, Intel | `orm2-<version>-darwin-x64.udcx` |
| Linux (the AppImage), x86_64 | `orm2-<version>-linux-x64.udcx` |
| Linux, aarch64 | `orm2-<version>-linux-arm64.udcx` |
| Windows | `orm2-<version>-win32-x64.udcx` |

Install it with **UDCode > Extensions… > Install from Package…**, or from a
shell with `UDCode --install-extension orm2-<version>-<platform>.udcx`, then
start UDCode again. A package states which UDCode versions it is for
(`engines.udcode` in its `package.json`: 0.22.6 and later 0.22 releases), and UDCode refuses one built for
another version or another platform.

## Using it

**File › New › File from Template…** (⌘N) lists two entries in its ORM2
section:

- **ORM2 Model**: a new model as NORMA starts one, with one diagram, opened
  untitled in the editor; Save names it.
- **ORM2 Flow**: its options, as Xcode's "Choose options for your new
  file", are one of the models in the window's folder (the open model to
  start with) and the flow's name (the model's to start with). Create
  writes `<name>.flow` beside the model, where the flow's `Model` finds it,
  and opens it; a name a flow there already has is refused. Previous goes
  back to the template chooser.

The extension adds them as a VS Code extension adds to New File…: its
LanguageInfo.plist's `contributes` puts the commands `orm.newModel` and
`orm.newFlow` in the `file/newFile` menu, and the extension registers their
handlers as it loads.

Opening a `.orm` file from the project navigator shows the model in a tab
of its own, and the editor's parts spread over UDCode's window the way an
Xcode editor's do:

| Part | Where it goes in UDCode |
|---|---|
| The diagram, its page and the alignment bar | The tab |
| The model browser and Search | The tab's Document Outline, on the diagram's left (O, S) |
| The inspector | The inspector pane's **Element** tab, after **File** |
| Verbalization, Fact Entry, Population | The bottom area, beside the debugger and the terminal (V, F, P) |
| The Insert palette | The **Library**: View > Show Library (⇧⌘L) |
| The model's issues | The Issues navigator, under the document; choosing one selects its element |
| The Model, Diagram, Core Data and Query menus | The **Editor** menu |

These parts are shown while the ORM tab is in front and go away when
another tab comes forward. ORMDesigner arranges the same parts in its own
window.

The document is the model itself (a UDCode custom document): the file is
read once, and the editor changes the model's objects. Its XML is written
only when it is needed: at saving, or while a tab of its text shows it.

- **Undo** and **Redo** are the model's. Undoing puts back the objects a
  change touched; nothing is read again.
- **Saving** and the tab's unsaved dot are the model's: the dot shows while
  the model differs from what was last saved, undo included. Saving writes
  the XML the way NORMA lays it out, changing only what changed. One
  exception is the first change to a file that NORMA saved: ORMKit drops
  what NORMA generates from the model (its relational bridge and its list
  of model errors), and NORMA regenerates both when it opens the file.
- **Source control** shows what changed in the saved file.
- **View > Open as Text** shows the XML in a normal editor tab, with the XML
  mode's highlighting, beside the model's. The text follows the model while
  that tab is open. Text typed there becomes the model as one step, which
  undo takes back; text that is not a model stays as typed, and the file
  can't be saved, until it is a model again.

A file that is not a model (broken XML, say) opens with a message
explaining why, and offers to show it as text.

### Flows

A `.flow` file ([FORMS.md](FORMS.md), Flows) opens in a tab of its own,
with ORMDesigner's flow designer: the model's forms and lists to place,
the canvas with each screen drawn with its form's outline, what is wrong of
the flow, the inspector, and Play, which walks the flow over the model's
sample population. The model is the one the flow names, read from beside
the file. As with a model, the text is the flow: each change is one edit
of it, so undo, saving and source control are the document's, and the text
changed elsewhere is read again. `Samples/Fleet.flow` is one to try.

## How it is built

`UDCodeExtension/` contains the extension:

- **`ORM2Extension`**, its principal class. It declares the `orm` mode in
  `LanguageInfo.plist`, which borrows the XML mode's grammar. It opens an
  `.orm` file as an `ORM2Document` (`-workbench:openCustomDocumentAtURL:…`),
  provides the editor for it, and adds ORMDesignerKit's menus
  (`+[ORMModelViewController modelMenuItems]`) to UDCode's Editor menu.
- **`ORM2Document`**, the model as a `UDCustomDocument`. It holds an
  `ORMEditor` on its own undo manager, which UDCode uses while the model's
  tab or its text is in front. It is edited while the editor's `version`
  differs from the one it had when read or saved. Its text
  (`-textOfDocument`) is `-[ORMEditor dataForSaving]`. Text applied
  (`-applyText:error:`) is read into a new editor, which replaces the old
  one as an undoable step.
- **`ORM2EditorViewController`**, the tab, loaded from `ORM2Editor.xib`. It
  holds an `ORMModelViewController` in its hosted mode
  (`-initHostedWithEditor:`), over the document's editor, and shows the
  document's next editor, keeping the page, the selection and the inspected
  element where they still exist. Hosted, the
  editor's view is the tool bar, the Document Outline and the diagram. The
  inspector, the panes under the diagram and the Insert palette become view
  controllers of their own, which the tab hands to UDCode through
  `UDEditorPanes`. The model's issues (`ORMIssueFinder`) become the
  document's diagnostics, placed at the line where their element's id
  appears in the text as UDCode has it. They are found again when that text
  changes.
- **`ORM2FlowEditorViewController`**, a `.flow` file's tab (the `ormflow`
  mode), loaded from `ORM2FlowEditor.xib`. It reads the flow from the text
  and the model it names from beside the file, and shows
  `ORMFlowWindowController`'s view (`-hostedView`) in the tab, writing each
  change of the flow's editor back as edits of the text.
- **`ORM2NewFlowSheet`**, the ORM2 Flow options, loaded from
  `ORM2NewFlowSheet.xib`: the models `+[ORM2Document modelURLsInFolder:]`
  finds, the name, and what keeps them from making a flow. The
  extension's `-newFlowInWorkbench:` runs it, writes the flow
  (`+[ORMFlow flowNamed:ofModelAtURL:]`, `-URLBesideModelAtURL:`) and shows
  it.
- **`ORM2TextDiff`**, a Myers line diff, for the flow's tab. It produces
  the runs of lines that differ, each starting and ending on a line
  boundary, so an edit never splits a CRLF.

It builds against UDCode's SDK, the `udcodekit` archives attached to each
UDCode release, pinned by `UDCODEKIT_VERSION` in `.github/pins.env`. It
uses the same GNUstep stack as that UDCode release (`GNUSTEP_PATCHES_VERSION`)
and the same DiagramKit (`DIAGRAMKIT_VERSION`). At run time the extension
uses UDCode's own copies of these, because two copies of the same classes
cannot be loaded into one process. On GNUstep the top `GNUmakefile` builds
it only where the SDK is installed. On a Mac, `Makefile.apple` builds it
only where `.deps` contains `UDCodeKit.xcframework`.

`Scripts/udcx.sh <version> <directory>` packages it for the platform it runs
on:

- **The bundle carries what UDCode lacks.** On GNUstep, ORMDesignerKit is
  compiled into the bundle and its XIBs are among the bundle's resources.
  It can't be a framework inside the bundle there: gnustep-base finds a
  framework's resources from its DLL's folder, and Windows looks for the
  bundle's libraries only beside the bundle's DLL. Next to the binary go
  ORMKit's and ORMRuntime's libraries, ODataKit's (with OTelKit), and
  FreeCoreData's Core Data. On Linux each library gets an `$ORIGIN` runpath
  so the libraries find one another. On a Mac, all of these, ORMDesignerKit
  included, are frameworks in the bundle's `Contents/Frameworks`.
- **What UDCode has is left out:** GNUstep, DiagramKit, UDCodeKit and the
  system's libraries. The running UDCode's copies are used.
- **Licences:** ORMKit's own (LGPL 2.1, with its source at the release tag
  that package.json's `repository` points to), plus DMTabBar's and each
  carried library's, fetched from the release tag it is pinned to.
- **On a Mac** it is signed with `$CODESIGN_IDENTITY`. UDCode's hardened
  runtime loads only code signed by its own team, and the release
  workflows sign the package as they sign the apps, then notarize it.

The release workflows run that script through `.github/release/udcode.conf`
(gnustep-release-actions' `scripts/udcode-extension.sh`) and attach each
package to the release.

The tests in `UDCodeExtension/Tests` (`ORM2Tests`, run by `make check` and
by `make -f Makefile.apple check`) drive the tab through UDCode's own
document and text model. They check that:

- a model opens as its document, unedited, its text the file's;
- a change is a step of the model's undo: undone, the same objects are put
  back, the document is as saved, and its text is the file's;
- text typed is made the model as one step, and text that is no model is
  refused with the reason;
- a text that is not a model opens as text, and its tab says why;
- the model's issues are the document's diagnostics, at their element's line;
- the editor and the tab are in the responder chain;
- the line diff turns one text into the other.
