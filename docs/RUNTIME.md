# The runtime: tables and a driver

An app built from an ORM model needs the model's behaviour at run time:
- its queries;
- the rules Core Data cannot check ([RULES.md](RULES.md), [COREDATA-MAPPING.md](COREDATA-MAPPING.md));
- the derived and stored fact types kept up to date ([DERIVATION.md](DERIVATION.md));
- the entity types kept in several entities ([JOINED-ENTITIES.md](JOINED-ENTITIES.md)).

It does not need the full ORMKit framework: the `.orm` document, the
model, the editors, the mapper or the verbalizer.

Today that behaviour is generated as Objective-C, written as text by
`ORMCoreDataValidation` and `ORMJoinedFacade`:
- about 300 lines of helpers live in `@"..."` literals;
- each rule, derivation and joined type is emitted as code around them.

This does not hold up:
- The emitted code is compiled only when a model generates it. Tests
  build it with clang and load it, on Apple only, so GNUstep never runs
  it.
- Each new shape needs an emitter of its own. A derivation is a key-path
  walk (`PFXDerive`) because that is all the emitter writes. A count, a
  not or a join through a member would each be another emitter.
- The same behaviour is written twice: once as the interpreter ORMKit runs
  for the designer and sample populations, and once as emitted text.

## The parser generators' answer

Lexer and parser generators met this long ago. They take one of three
approaches:
- **Code.** re2c, and ANTLR's recursive descent, emit the logic itself.
- **Tables.** flex and yacc/bison emit tables, read by a driver written
  and tested once (`yylex`, `yyparse`).
- **Both.** bison writes tables for the automaton, and code where the
  grammar has its own: the semantic actions, and `y.tab.h` with the token
  numbers and `YYSTYPE`.

ORMKit takes the third: tables for behaviour, code for the typed surface.

- **The tables** are the plans: queries, rules, derivations and joined
  types as data, in property lists in the app's resources.
- **The driver** is a small library, `ORMRuntime`, that runs them. It is
  ordinary Objective-C, compiled and tested on both platforms.
- **The generated code** is declarations, as `y.tab.h` is: the façade
  classes' properties, typed query methods, the validation categories
  that call into the driver, and loading the tables.

The tables are trees, not a stream of instructions. Parser tables are
flat because an automaton is; a plan nests, as a not around a count around
a join does. A plan is to `ORMRuntime` what an archived `NSPredicate` in a
compiled Core Data model is to Core Data: a tree, interpreted. Flattening
it would gain nothing, since running a plan costs its fetches, not its
dispatch. It would also lose `-[ORMQueryPlan text]`, which prints a plan
for reading.

## What is there already

The plan is already model free. `ORMQueryPlan.h`, `ORMQueryInterpreter`
and `ORMCursor` import only Foundation, Core Data and ODataKit's
`ODataPropertyMapper`, and each other. Nothing of `ORMModel`, `ORMCDModel`
or NSXML is in them. The planner, which needs the model, makes plans; the
interpreter only runs them. So the split is where the code already divides:

| | ORMKit (tools, designer) | ORMRuntime (apps, and ORMKit) |
| --- | --- | --- |
| queries | `ORMQuery`, `ORMQueryPlanner`: from the model to plans | `ORMQueryPlan`, `ORMQueryInterpreter`, `ORMCursor`, `ORMQueryOData`: plans run, or sent |
| tables | written: the generator | read: the archive |
| rules | which constraints, as which plans or checks | the checks, at validation and at save |
| derivations | which, in what order, reached back from which changes | the save hook: affected roots, derive, store |
| joined types | members, correlations, held properties | the façade's base class, member rows kept up |

ORMKit links ORMRuntime. Its own dynamic path (`ORMDeriver`,
`ORMRuleChecker`, the population store) runs on the same driver as
the apps, so one implementation is tested by both.

## The tables

One property list for each mapping, `<Name>.ormplans`, written beside the
validation files and added to the app's resources. It is an XML plist, so
a change to the model shows as a readable diff.

```
{
  format = 1;                      // the driver refuses a later major
  model = "Company";
  queries = { Reporting = { read = Employee; where = {...}; columns = (...); }; ... };
  rules = { Employee = ( { constraint = "..."; text = "..."; note = "..."; keys = (...); check = {...}; deontic = NO; } ); ... };
  derivations = ( { text = "..."; root = Employee; plan = {...}; target = reportsTo; kind = objects; backs = (...); } );
  joined = { Customer = { hub = CRMCustomer; members = ( { entity = BillingAccount; via = CRMCustomer; on = ((userId, userId)); outer = YES; holds = (balance); } ); }; };
  seeds = ( { entity = DistanceUnit; key = (code); values = { code = mi; factor = "1.609344"; }; refs = {}; } );
}
```

- **A plan** is archived node for node: conditions by kind, paths as
  variable and steps, values, definitions by name, columns.
  `-[ORMQueryPlan propertyList]` writes it, and
  `+planWithPropertyList:error:` reads it back, checking each part.
- **A rule's check** is a tree of a few kinds the driver knows
  (`ORMRuleCheck`): presence, all, any, not, counts, set comparisons,
  ring properties (`ring = ( acyclic ); key = reportsTo`), uniqueness
  across the entity's objects (`unique = ( catalog, sku )`, a fetch),
  comparisons and ranges. A constraint query's is its plan:
  `{ not = { plan = ... }; }`, the object violating the rule where the
  plan's condition holds of it.
- **A rule's note** is what a violation of it says, in the words of the
  domain: the model's note of its constraint, rule query or subtype
  fact. A rule the generator makes itself and the model has no note for
  says itself in plain words: a value range ("A person's age is from 0
  to 17 or from 65 to 120."), an absorbed value's parts set together ("A
  trip's length has both a quantity and a distance unit, or neither."),
  a link's required part ("A vehicle driver needs a user."; of a fact of
  three or more roles, "Where an event was held in a country in a year,
  the country is needed.") and a derived supertype ("A fill up is always
  a metered event."). A simple mandatory with no note says the note of
  the uniqueness over its role, the two saying "exactly one" together.
  The `text` is the verbalization, which a violation keeps under
  `ORMVerbalization`.
- **A derivation** is its plan, the property it sets, and the trails back
  from what it reads to its root. The generator writes the derivations
  in dependency order.
- **A joined type** is its members as the mapper names them, and its
  façade's properties, each the key and the entity that keeps it.
- **A seed** is an object of the model's reference data
  ([EXPRESSIONS.md](EXPRESSIONS.md#conversion-is-reference-data-and-arithmetic)):
  its entity, the key that finds it, its values (a decimal as its text)
  and the seeds its to-one relationships reach, by index.

The tables are made when the code is: by Synchronize, `ormtool coredata`
and `ormtool validation`. Planning stays in ORMKit, and the driver never
plans.

## Forms

A form ([FORMS.md](FORMS.md)) is a table of its own, `<Form>.ormform`,
which `ormtool xforms` writes beside the form's XForms document. It is
what the document's abstract names stand for, read by ORMRuntime's
`ORMForm` (`+formNamed:error:` finds it as `+[ORMTables tablesNamed:]`
finds tables):

```
{
  format = 1;
  form = RecordFillUp;
  entity = FillUp;
  key = id;                                  // the anchor's key's element
  elements = ( { name = mileageQuantity; kind = value; type = "xsd:decimal";
                 column = 3; part = 0; written = YES; },
               { name = driver; kind = reference; entity = User; key = email; ... }, ... );
  read = { ... };                            // form:read, its parameter $id
  choices = { driver = { all = {...}; plan = {...}; dependsOn = ( vehicle ); };
              customer = { identify = {...}; identifiedBy = ( customerEmail ); }; };
  checkedWhereSubmitted = ( "If some Event had driver some User ... then that User drives that Vehicle." );
}
```

- **Parameters.** A plan's constant may be a parameter (`{ parameter =
  vehicle; type = UUID; }`, printed `$vehicle`), its value given where
  the plan runs: `-[ORMQueryPlan planBinding:error:]` puts each in its
  place, and the interpreter refuses a plan whose parameters have none.
  ORMKit plans a form's read and choices with a stand-in for each value
  and makes it a parameter after, so the planner itself has none.
- **An element** is where the read has its value (a column, a compound's
  part of the column's list), what it holds, and whether a save writes
  it (what is entered or given; never what is shown or computed).
- **A reference found by its key** (FORMS.md, D6) has role `identified`;
  the elements entered to find it name it (`identifies = customer`) and
  are not written; its `identify` plan, its parameters theirs, finds the
  object, before a save and as they are entered (`ORMFormSession`).
- **The instance** is a dictionary of texts by element, in xsd's lexical
  forms: the XForms instance's XML is the host's.
- **The store:** the read and the choices run by the interpreter; a save
  writes the instance into the anchor's object (found by its key, or
  made and given one), references found by their keys, and saves the
  context. A refusal is said by element, from each error's
  `NSValidationKeyErrorKey`, and the object is put back as it was.
- **The service:** the read and the choices as `ORMQueryOData` requests,
  a repeat's rows one each; the save as an `ORMFormRequest`: a POST (a deep
  insert, owned objects and rows within; a new object with no key given
  one where the key is a UUID or text, as the store does, the service's
  answer read back), or a PATCH of what changed with
  the ETag, rows as a delta; a reference bound (`Vehicle@odata.bind`),
  every name the service's. A form with an `action` is submitted to it
  (`-actionRequestFor:model:error:`) instead. An error body's details
  come back by element, by their targets. Sending them is the host's.
- **The parts.** The contract (`ORMForm.h`) reads the table and works out
  instances and where an error is said; the store's side
  (`ORMForm+Store.h`) and the service's (`ORMForm+Service.h`) are
  categories of their own, so that an app, or a port of the runtime, takes
  what it needs. `ORMFormSession` holds the values and asks its source:
  `ORMFormStore` (a context) or `ORMFormService` (the service, its
  requests sent by a transport). Each step has an asynchronous form, its
  answer in a completion; the forms that wait for it turn the run loop
  meanwhile, and a page, which cannot wait, has only the first.

## The generated code

Declarations, and calls into the driver:

```objc
// CompanyValidation.m
@implementation Employee (ORMValidation)
- (BOOL)orm_validateConstraints:(NSError **)error
{
    ORMValidator *validator = [ORMValidator validatorNamed:@"Company" error:error];
    return validator != nil && [validator validate:self error:error];
}
@end

// The façade, typed; its properties are the driver's
@interface Customer : ORMJoinedObject
@property (nonatomic, strong) NSNumber *userId;
@property (nonatomic, strong) NSNumber *balance;
@end
@implementation Customer
@dynamic userId, balance;      // resolved by ORMJoinedObject from the table
+ (NSString *)tablesName { return @"Customers"; }
@end

// A query, by name
+ (ORMQueryResult *)polyglotsInContext:(NSManagedObjectContext *)context error:(NSError **)error
{
    return [[ORMTables tablesNamed:@"Company" error:error] runQuery:@"Polyglots" inContext:context error:error];
}
```

- `+[ORMTables tablesNamed:error:]` reads `Company.ormplans` once, from the
  main bundle or a framework or bundle loaded, unless tables of the name
  were registered (a test's, a download).
- A query is two methods of `<Name>Queries`: run in a context, or as a
  request to the model's OData service. A list, a calculation, and the
  rule of a subtype that is no entity of its own (which objects are of
  it).
- `orm_prepareForSave:` loads the tables and calls `ORMSaveHook`: derive,
  prepare the joined types, check the rules, report.
- `+[<Name>ReferenceData seedContext:error:]` puts the reference data in
  a context: each seed found by its key or inserted, and given what the
  reference data says, a user's change to it put right. An app calls it
  before a store is first used, and after an update.

## Testing

- **The driver:** its own tests, on Apple and GNUstep, over SQLite stores.
  They cover the derivations, rules and joined-object cases the emitted
  code covers today, and the gaps listed in JOINED-ENTITIES.md.
- **The generator:** tables compared as property lists. No clang, no
  `dlopen`.
- **End to end:** the tables a model makes, loaded into the driver,
  against a store: on both platforms, where today it is Apple only.
- **The archive:** every plan the query tests make goes through an XML
  property list and back unchanged (`-[ORMTestCase archived:]`). The
  plans the query tests run, and every query of every sample model, are
  run from the copy read back.

## Costs

- **The format has a version.** A driver refuses tables of a later major
  version, and reads every earlier one it knows. The generator writes the
  latest.
- **Apps link ORMRuntime.** It has no ORM model, and depends on
  Foundation, Core Data and ODataKit (its property mapper, and its client
  library's query builder, which writes the requests' URLs).
- **OData:** `ORMQueryOData` reads only the `NSManagedObjectModel`, as the
  interpreter does, so it is the runtime's. ORMKit's ways to make one of
  an `ORMCDModel`, or of a query, planned first, are a category of its own
  (`ORMQueryOData+ORMKit.h`).
- **Speed:** a plan interpreted, not compiled; what it costs is measured
  (below), and must stay linear in what it reads.

### What it costs

A benchmark (vehicles and their fill-ups, populations growing tenfold,
each query in a fresh context on SQLite) times each shape of plan. What
the first runs found, and what fixed it:
- **Rows are tuples** (`ORMTuple`), made once where a row is made (a run's
  `-rowsOf:`, a service's rows) with a hash of their values, and used as
  they are where rows are kept apart (Distinct, a bag's groups). An
  NSArray's hash is its count: a set of rows of one width compared each
  new row with all before it. A page gives the app plain arrays.
- **An aggregate is made once for each group** of its bag, not once for
  each row that asks for it.
- **An exists that binds nothing used is a semi-join:** one member that
  holds is enough. A bag's existential step had multiplied its ways by
  every member.
- **Each identifier is indexed** ([COREDATA-MAPPING.md](COREDATA-MAPPING.md)):
  a page seeks on the key, which without an index made the store sort the
  rest of the table for every page.

- **A collection shared through a to-one is grafted** (OData): what is
  checked through it ("the fill-up of the vehicle at the previous
  odometer") is not expanded with each object read, which was quadratic
  over the wire (a vehicle of 600 fill-ups: 360,000 objects), but read
  once for each page's owners not yet read in the run, and put in their
  JSON (`FillUps of each page's Vehicle, once each: GET FillUps?...`).

With these, plain reads, joins, computed columns, sorts and per-object
aggregates take about ten times as long for ten times the objects (100,000
fill-ups: 0.6 s to list each with its vehicle, 2.4 s computing a column,
1.3 s for a total per vehicle). "The one before" (an aggregate of the
earlier ones of the same vehicle) is decorrelated
([QUERIES.md](QUERIES.md#decorrelation)): a window over each vehicle's
fill-ups, made once in a run, its existence a window's count, and the
fill-up at the previous odometer looked up by it: 5 s for 100,000 where it
took 480 s, 0.58 s for one vehicle of 10,000. The same where the member is
reached as a supertype and taken down to a subtype ("Record is of that
Vehicle, is Event, is FillUp2"), its values are parts of a type absorbed
into it (a distance's quantity and unit), and it is partitioned further
by what equals the object's (the same unit): one vehicle of 3,000 such
records, 92 s to 0.17 s against Core Data. A stored derivation over a
window is worked out at save the same way.

Not yet:
- **More decorrelation.** Still a bag of the whole query, read for each
  object: a window whose key or value is of another entity the member
  reaches (a fill-up's station's price), one whose member is reached
  through more than one to-many, and an aggregate for several groups
  above it (ConQuer-II's "for Branch, Year").
- **An existence the service asks of a grafted collection.** "The one
  before" down subtypes still has the service check that some record of
  the vehicle is such a fill-up (`Vehicle/Records/any(...)`), which Core
  Data on the Mac says as a correlated `COUNT`: a vehicle of 3,000
  fill-ups takes 65 s there (FreeCoreData's `EXISTS`, and the runner's
  own lookup over the graft, are fast).
- **Flat typed values.** Values boxed as objects (NSNumber, NSDecimalNumber,
  key-value coding for each path) are most of what a row costs now. Column
  kinds are known when a plan is made: a tuple can be a flat array of
  typed values, compared, hashed, computed and aggregated in C, boxed only
  where rows reach the app. Dataphor's interpreter boxes every value and
  row, and is the cautionary tale.

## Steps

1. **Extract** (done). `ORMQueryPlan`, `ORMQueryInterpreter` and
   `ORMCursor` are in `ORMRuntime/`, with no change in behaviour. ORMKit
   links it, and imports `<ORMRuntime/ORMRuntime.h>` where the framework
   is, `"ORMRuntime.h"` from the tree beside it otherwise. Build it
   before ORMKit on GNUstep (`make -C ORMRuntime`).
2. **Archive** (done). Plans had a property list form already. Every plan
   the tests make now goes through it, written as XML and read back, and
   is run from what is read. That found the reader refusing a
   calculation's `value` and `distinct`.
3. **Derivations and the save hook** (done). `ORMTables` reads the tables,
   and `ORMSaveHook` walks back from the changes and derives, asking each
   plan of the affected objects in memory. The generator writes
   `<Name>.ormplans` and calls the driver from `orm_prepareForSave:`.
   `PFXDerive`, `PFXRoots` and `PFXWalk` are gone, and so is the limit to
   plain chains.
4. **Rules** (done). Each rule is a check: a few kinds the driver knows
   (presence, counts, set comparisons, ring properties, comparisons,
   ranges) and plans for constraint queries. `ORMValidator` checks them,
   and the validation category calls it. The emitted helpers left are the
   three the joined types' code uses.
5. **Joined types** (done). `ORMJoinedObject` is the façade's base class,
   and each type's members and properties are its table. The façade
   classes are declarations: typed `@dynamic` properties, and the tables'
   name. The save hook prepares the types' hub objects. Nothing is
   emitted but declarations, and the joined tests run the driver on both
   platforms, through a façade class of their own.
6. **Queries for apps** (done). The generator writes each list and
   calculation the store can run into the tables, and `<Name>Queries`
   runs it by name, in a context or as an OData request. `ORMQueryOData`
   moved into ORMRuntime. Rows are arrays, as `ORMQueryResult` has them;
   a class of typed rows for each query is for later.
7. **Remove the emitters** (done along the way). What the generator writes
   is declarations, and one-line calls into the driver.

Each step keeps the tests passing, and steps 3 to 5 each replace one
emitter.
