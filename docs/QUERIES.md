# Conceptual queries

ORMKit's queries follow ConQuer, Bloesch and Halpin's conceptual query
language (Halpin, "Conceptual Queries", *Database Newsletter* 26:2, 1998;
Bloesch and Halpin, "Conceptual Queries using ConQuer-II", ER '97). A query
is written in the model's terms: its object types and the fact types they play
in. It never mentions the store's entities, attributes or key paths. A query
stays valid when the mapping changes (an object type absorbed, a subtype
flattened, a fact type made many-to-many); only the requests made from it
change.

## From a query to rows

A query goes through three stages. The middle one, the plan, is where all
the ORM-to-Core-Data thinking happens, once, for both backends.

```
conceptual query  --ORMQueryPlanner-->  plan  --ORMQueryInterpreter-->  Core Data fetches  --> rows
(ORM terms)         (+ a mapping)       (entities,                        (and checks on
                                         properties)  --ORMQueryOData-->   what they return)
                                                                          OData requests
```

1. **The query**, in the model's terms: start at an object type, follow
   fact types, tick what to list, add conditions. It never mentions
   entities, attributes or key paths. The same query is also logic, which is
   how FORML reads it out.
2. **The plan** (`ORMQueryPlanner` → `ORMQueryPlan`): the same query said in
   the mapped Core Data model's entities and relationships, for no store in
   particular. This is where the mapping is consulted: which property each
   fact type became, whether City is an entity or absorbed into Employee,
   whether a subtype has its own entity. It decides scopes, correlation and
   joins.
3. **A backend** says the plan in its store's terms:

   | Who asks | Backend | What it makes |
   | --- | --- | --- |
   | an application that holds the store, such as one implementing a service with ODataKit | `ORMQueryInterpreter` | Core Data fetches, as many as the plan takes, and checks on what they return |
   | an application, report or service that calls the API | `ORMQueryOData` ([ODATA.md](ODATA.md)) | requests to the service ODataKit makes of the model |

A plan is public data: it is written as a property list and read back. So
it can be made where the model is edited and run where the store is.

`ormtool query model.orm Q4` prints every stage. Here is the paper's Q4 on
[Samples/Company.orm](../Samples/Company.orm): who supervises an employee
who lives in the same city but was born in a different country? Names
added.

**1. The query**, as ConQuer's outline. Labels (`City1`) say "the same
city":

```
Employee1 (shown)
  + lives in City1
  + was born in Country1
  + supervises Employee2 (shown)
    + lives in City1
    + was born in Country2 <> Country1
    + has EmployeeName (shown)
  + has EmployeeName (shown)
```

**The same query in FORML**, read out of its logic:

> List each Employee1, Employee2, EmployeeName1 and EmployeeName2 where
> Employee1 lives in some City and was born in some Country1 and supervises
> Employee2 that lives in that City and ... Country2 is not Country1.

**2. The plan.** Each step became the property the mapping made of its fact
type. "Supervises" is to-many, so it became `some employees as x1`, with x1
standing for each supervised employee. The second "City1" became a
comparison with the first: `x1.city is city`.

```
read Employee
where city is set and country is set
  and some employees as x1 has (x1.city is city and x1.country is set
                                and not (x1.country is country)
                                and x1.employeeName is set)
  and employeeName is set
list self (nr), x1 (nr), x1.employeeName, employeeName
```

**3a. Core Data.** The interpreter says the plan as a fetch request. Here it
is one fetch; a plan can take several:

```
fetch Employee where (city != nil) AND (country != nil)
  AND (SUBQUERY(employees, $x1, ($x1.city == city) AND ($x1.country != nil)
                                AND (NOT ($x1.country == country))
                                AND ($x1.employeeName != nil)).@count > 0)
  AND (employeeName != nil)
```

**3b. OData.** The same plan as a request to the service:

```
GET Employees?$filter=City ne null and Country ne null
  and Employees/any(x1:x1/City/Id eq $it/City/Id and x1/Country ne null
                    and not (x1/Country/Name eq $it/Country/Name)
                    and x1/EmployeeName ne null) and EmployeeName ne null
  &$select=Nr,EmployeeName&$expand=Employees($select=Nr,EmployeeName)
```

**Rows**, from the sample's population, one per way the conditions are met:

| Employee1 | Employee2 | EmployeeName of Employee2 | EmployeeName of Employee1 |
| --- | --- | --- | --- |
| 2 | 10 | Fay | Bea |

Bea (2) lives in Sydney, was born in Australia, and supervises Fay (10), who
also lives in Sydney but was born in the UK.

The rest of this document covers each stage: the outline's notation
([Outline](#outline), [Correlation](#correlation)), the logic
([FORML](#forml)), the plan ([Plans](#plans)), the interpreter
([The interpreter](#the-interpreter-running-a-plan-against-core-data)), and
joins that no relationship makes
([Joins through absorbed object types](#joins-through-absorbed-object-types)).


A step through a derived fact type that is not stored is put as its
derivation's path before planning ([DERIVATION.md](DERIVATION.md#planning-through-one)).

## The plan, as Query-by-Example

A plan is close to Query-by-Example (QbE): it names entities and their
properties, binds example variables, and lists what is marked for output.
Q4's plan as QbE skeletons, with `P.` marking what is printed and `_c`, `_k`
the example elements that join the rows:

```
Employee | nr      | city | country | employeeName | supervisor
         | P._e1   | _c   | _k1     | P._n1        |
         | P._e2   | _c   | _k2     | P._n2        | _e1

condition: _k2 <> _k1
```

| QbE | The plan |
| --- | --- |
| a skeleton row for the entity read, with `P.` | `read Employee` ... `list` |
| a row joined by an example element | `some employees as x1 has ...` |
| an example element used twice | `x1.city is city` |
| a constant in a cell | `x1.nr = 52` |
| a `¬` row | `not (...)` |
| `CNT.`, `SUM.` in a condition box | `number of ... > n`, `sum of ... > n` |

The plan keeps something QbE flattens away: the **tree**. Every plan has one
entity it reads, and each condition sits in a scope:
- under `some ... as x1`, x1 is each member;
- under `not`, nothing inside is bound outside it;
- under `number of`, members are counted per object read.

Both backends are trees of the same shape. A Core Data fetch is one entity
and a predicate whose `SUBQUERY(...)` nest; an OData request is one entity
set and a `$filter` whose `any(x1: ...)` lambdas nest. From QbE's flat rows
those scopes would have to be worked out again: which row is the root,
which joins are to-many, how far a `¬` reaches. That is exactly where
correlation (Q4, Q5) gets subtle. The ConQuer outline already has them, so
the plan carries them through.

In QbE terms, the plan is QbE with its scopes kept: one skeleton row per
`read` and per `some`, nested as the outline nests them.

## Outline

A query is an outline. It starts at an object type. Each line below an object
type is a **step**: a fact type, entered by the role that object type plays,
leading to the object types that play its other roles. Ticked object types are
listed in the result. A condition compares a value, or an entity's identifier:

```
Employee (shown)
  + lives in City
    + is location of Branch = 52
```

lists each employee who lives in the city where branch 52 is. The query moves
through City, which is a conceptual join. Nothing in it says how a city is
identified (a name, a state, a country).

| In the outline | Meaning |
| --- | --- |
| `X (shown)` | X is listed; in a form, X is shown ([FORMS.md](FORMS.md)) |
| `X (entered)` | in a form, X is entered: the user gives its value |
| `X = ?` | in a form, X is given: its value comes in as the form is opened |
| `X = v`, `<>`, `<`, `<=`, `>`, `>=` | a condition on X's value, or on its identifier |
| `X in ('Maintenance', 'Repair')`, `X in (4, 5)` | X is one of a list: any of its values (planned as equalities, any of them; in NORMA's path, a value range for each) |
| `+ not ...` | there is no such step |
| `+ maybe ...` | the step if there is one: listed, but leaves nothing out (the outer join) |
| `+ count(X) for Y > n` | how many X each Y has, compared |
| `+ total(Salary) for Branch > 1000000` | an aggregate (count, total, avg, max, min) of a node the step reaches, for each object above it |
| `+ count(Language) for Branch > 1` | the same for a node further above (ConQuer-II's for-clause): the languages of all a branch's employees |
| `+ max(Salary) for Employee > avg(Salary) for Branch` | an aggregate compared with another, of the same node, for another node above |
| `Branch (descending)` | the results in descending (`(ascending)`: ascending) order of that node |
| `+ or ...` | the node's steps are alternatives, not all required |
| `+ is Professor` | a subtype link, from the supertype or from the subtype |
| `Session + has Cinema` | a link fact type: from an objectifying type to a player of its fact, or back; planned as the objectified fact type's entity's relationship |
| `City1` | a label: nodes of one object type with the same label are the same object |
| `+ Car1 (shown) is owned by that Person` `+ or works at Garage` `+ keeps Car1 (shown)` | alternatives that list the same node (by its label): one column, the rows of each alternative together ([below](#alternatives-that-list-one-node)) |
| `Country2 <> Country1` | a condition comparing two nodes of the same object type |
| `Length = Kilometres2 - Kilometres1 > 100 (shown)` | a value node: computed from nodes before it, under the node it is for, listed and compared as a node is ([EXPRESSIONS.md](EXPRESSIONS.md)) |
| `Previous = max(Moment2) for FillUp1` | an aggregate as a value node, for the node it is under or above: compared with (`+ was at Moment3 = Previous`), used in arithmetic |

A step reads from the role it enters by: "is location of" is the inverse
reading of "Branch is located in City". When a fact type has no reading that
starts with that role, the step uses another reading, with "that X" in
place of the role.

### Reading an outline back

An outline, as `-outlineText` writes it, is read back into the query it
says (ORMOutlineReader), as one change:
- The first line is the root. Digits after the name are a label, then
  come a condition and the node's marks in parentheses: `(shown)` ticks
  it, `(ascending)` or `(descending)` sorts by it, `(shown, descending)`
  both.
- Each `+` line indented under a node is a step from it. It reads a fact
  type from the role the node's object type plays, with each other role's
  node written in its place, after `or`, `not` or `maybe`. Any of the fact
  type's readings will do: the one the outline writes ("is involved in
  ServiceText"), or another ("ServiceText involves that Service"). The one
  the outline writes is taken before another, so a written outline reads
  back as the same steps; among those, the longest reading that matches.
- Under a step, `+ count(X) for Y > n` (or total, avg, max, min, compared
  with a value or with another aggregate) is its aggregate. `X:` turns to
  the steps of its node of X; the first node's need no such line.
- A condition with a designation for its value (`Country2 <> Country1`)
  compares two nodes.
- A line without `+` at a node's steps' depth, `Name = expression`, is a
  value node of that node (`Name: Type = ...` gives its value type), made
  once every step is; a comparison after the expression, outside its
  parentheses, is its condition.
- A constraint's first line (`It is impossible that:`), a calculation's
  (`Total of each Branch is total(Salary) of:`) or a form's (`Form
  RecordFillUp:`) says what the query is for.

A line it cannot read is refused with its number and why, and nothing is
made: `Line 2, "+ flies to Mars": no fact type of Employee reads so`. The
Queries window copies a query as its outline (Edit > Copy) and makes one
of an outline pasted (Edit > Paste).

## Correlation

ConQuer-II correlates by subscript. In the paper's Q4, "who supervises an
employee who lives in the same city as the supervisor but was born in a
different country?":

```
Employee1 (shown)
  + lives in City1
  + was born in Country1
  + supervises Employee2
    + lives in City1
    + was born in Country2 <> Country1
```

Both occurrences of City1 are one city. Country2 is compared with Country1.
In the logic, a label makes the nodes one variable. In the plan, the later
occurrence is compared with the earlier one. Inside a `SUBQUERY`,
a bare key path is the fetched object's, and `$x1` the member:

```
(city != nil) AND (country != nil)
AND (SUBQUERY(employees, $x1, ($x1.city == city) AND ($x1.country != country)).@count > 0)
```

When the earlier occurrence is out of scope (it is the member of a subquery
already closed), the later one must be among the objects that node's key
path reaches. Core Data's SQLite store does not translate `$x IN
ownsCars` inside a subquery correctly. So the condition is said the other
way round: from the member back along the inverse relationships to the
fetched object. Q5, "who owns a car, and does not drive more than one of
those cars?":

```
Employee (shown)
  + owns Car1
  + not drives Car1
    + count(Car1) for Employee > 1

(ownsCars.@count > 0)
AND (NOT (SUBQUERY(cars, $x2, ANY $x2.isOwnedByEmployees == SELF).@count > 1))
```

On GNUstep, evaluating a subquery's bare key paths in memory needs
gnustep-patches' `predicate-subquery` as revised on 2026-10-03. With it,
they mean the fetched object's paths; before it, GNUstep evaluated them
against the member.

## Alternatives that list one node

Alternatives that each list a node of the same label list one node, the
object either reaches: "who drives a car: its owner, or whoever works at
the garage it is kept at" lists each person and each car they drive, by
one way or the other.

```
Person (shown)
  + Car1 (shown) is owned by that Person
  + or works at Garage
    + keeps Car1 (shown)
```

Such a query is planned as one plan for each alternative, the other
alternatives left out (`-[ORMQuery variantsInModel:notes:]`), and split
again where an alternative has alternatives of its own that do the same.
Each lists the same columns, in the same order; the query's plan is their
union (`variants`): the interpreter reads each in turn, and gives each row
once. Over OData it is a request for each variant (`ORMQueryOData`), their
rows put together the same way: both cursors read their variants through
one `ORMUnionReader` (ORMCursor.h). Where the query sorts, each variant's rows come in the union's
order (`rowSorts`, by column; a variant sorted otherwise sorts its own by
them), and the cursor merges them a page at a time, the least row first.
A variant whose columns are not the others' is not run, with a note; nor
one whose entity is apart from the others' (the union reads the one each
is, or inherits).

Only alternatives reached through plain steps are split so. Under a not,
nothing is listed, and they are not. Under one maybe, the union's columns
of what is under it are its `outerColumns`: a row with none of them (the
outer join's none) is given only where no variant gives a row with some
and the other columns the same, so it waits till the variants are read.
Under more than one maybe, or a count, the query is not run, with a note.

Alternatives that say a node of one label without listing it (or under a
not) each find their own: "works at a garage that keeps or services a
car" is any car of either, not one car both find. Each alternative's node
gets its own label before the query is planned, unless a node outside the
alternatives has that label too: then it is that node's object, met again.

Asked of one object (a constraint's rule, [RULES.md](RULES.md)), a union
holds where any variant does: its predicate is theirs, or'd, where each
reads the union's entity; else it is asked in memory, each variant of the
object's entity.

A calculation may compute its node so ("a car's driver: its owner, or
whoever works at the garage it is kept at"): each variant computes the
node of its label that it has. A value calculation's check takes an
object's values from each variant together: two variants each finding one,
apart, are two values; where two each find several, which they may share,
it says "at least" the most either finds.
A derivation rule may say a fact type so: its columns are the roles, one
node of each label ([DERIVATION.md](DERIVATION.md#planning-through-one)).

## FORML

A query is also logic. The query is a relation: a variable for each node, and
the ticked ones as its columns. The verbalizer says it as it says derivation
rules (`-[ORMVerbalizer sentencesForQuery:]`):

> List each Employee where that Employee lives in some City that is location
> of some Branch and that Branch is 52.

## Plans

`ORMQueryPlanner` makes the plan. Each step follows the property the mapping
traced to the step's fact type (see [COREDATA-MAPPING.md, "Traces"](COREDATA-MAPPING.md#traces)). Every
ORM-level decision is made here, once, for both backends: scopes, correlation,
subtypes, aggregate paths, and joins.

A plan is a program, as a ConQuer-II query is: a sequence of named sets
(`ORMPlanDefinition`), each read by a plan of its own and free to use the
sets before it, then the set the plan reads. Its conditions may use any of
them. A set with parameters depends on the plan using it: on its object read
(`o1`), or on what is bound where it is used.

```
let join1 = read Branch where nr = 52
read Employee
where cityCityname = cityCityname, ... in join1
```

Its text (`-[ORMQueryPlan text]`):

| ORM | The plan |
| --- | --- |
| the root object type | `read Employee`; a subtype the root's required steps go down to, if any |
| a step to a value | `x1.rating > 5` |
| a step through a to-one | a path: `degree.rating > 5` |
| a step through a to-many, or an objectified fact type's entity | `some cars as x1 has ...` |
| a unary | `isRetired = true` |
| a subtype | `x1 is a Professor`, and a cast to read it as one |
| not, or | `not (...)`, `... or ...` |
| maybe | `maybe employee.cars as x2 has ...`: binds each member meeting the conditions, or none; asks nothing of the object read |
| count(X) > n | `number of cars > 1`, or `number of cars as x2 having ... > 1` |
| total, avg, max, min | `sum of x1.salary.usd over employees as x1 > 1000000`, with `having ...` where the steps below narrow the members |
| an aggregate for a node further above, or compared with another | an aggregate of a bag, as ConQuer-II defines them (below): `count of Language in bag1 where Branch is nr > 1` |
| a label met again, in scope | `x1.city is city` |
| a label met again, out of scope | `x2 is among ownsCars`: among what the trail reaches from the object read, and meeting the conditions the earlier occurrence had: `x2 is among ownsCars and x2.regnr = 'B'` |
| a label on an absorbed object type, met again | its parts compared: `x1.cityCityname = cityCityname and x1.cityStateCountry is cityStateCountry and ...` |
| a node compared with another | `not (x1.country is country)`, beside `x1.country is set`: a condition that holds of nothing (a not) does not say the step is taken |
| a step to an absorbed object type, nothing more said of it | each part that identifies it set: `cityCityname is set and cityStateCountry is set and cityStateStatecode is set` (a city with no state is none) |
| a step to a part of an absorbed object type | the absorbing entity's property: `cityCityname` |
| a step through an absorbed object type to an entity that absorbs it too | `... in join1`, a set the plan defines: `let join1 = read Branch where nr = 52` (below) |
| the ticked object types | `list self (nr), employee.cars (regnr)`: paths from the object read, an entity by its identifier; one identified by several values by those, in its reference scheme's order, as a list in the row: `x1.degree (degreecode, university.code)` gives `BSc, UQ` |
| a sorted listed node | `order by nr descending`, through to-ones |
| nothing sorted, only values of the object read listed (not it) | ordered by them, as D4 reads a table by its key: `order by country.name`, so equal rows come together |

### Aggregates of a bag

An aggregate for a node further above the step (ConQuer-II's for-clause), or
one compared with another aggregate, is taken over a bag. The plan defines
the bag as a set. Take "which branches' employees speak more than one
language between them":

```
let bag1 = read Branch where some employees as x3 has some x3.languages as x4
           list self (nr), x3 (nr), x4 (name)
read Branch where ... count of Language in bag1 where Branch is nr > 1
```

The bag is the whole query planned again, with three differences:
- Its aggregates are left out.
- It lists only the group node and the nodes from it down to the node
  aggregated.
- Each way those are bound is one row, once.

The aggregate is taken over the bag's rows whose group column is the group
here. So every condition of the query narrows the bag, including:
- conditions on the nodes between the group and the aggregated node;
- conditions beside the step.

For example, a total of Salary for Branch, under an Employee who also speaks
Latin, adds up only the Latin speakers' salaries. An employee's salary is
counted once, however many ways the query reaches it.

A bag is not read whole where that can be helped. When the group is reached
from the object read through to-ones, the interpreter runs the bag for each
slice it fetches, only for that slice's groups
(`bag1: run for each slice, where nr is among the slice's nr`). OData reads
it for each page in the same way ([ODATA.md](ODATA.md)). Otherwise, as for a
group under a `some`, the bag runs once, whole.

Reading the subtype matters. A store fetching Academic has none of
Professor's properties, so `chair.name = 'Informatics'` holds only of a
Professor. When every result must be a professor, Professor is what is read.

### Decorrelation

A bag of the whole query, for each group, is what ConQuer-II says, and
read as it says it is correlated: "the greatest odometer of the vehicle's
fill-ups below this one's" makes a row for each fill-up and each earlier
one of its vehicle, quadratic in a vehicle's fill-ups. Two shapes are
planned and run otherwise, as databases unnest a correlated subquery
(Kim, 1982; Neumann and Kemper, "Unnesting arbitrary queries", 2015):

- **An inequality is a window.** An aggregate over what one comparison
  relates to the group (`Previous = max(Odometer2) for FillUp1`, where
  FillUp2 is of FillUp1's vehicle and `Odometer2 < Odometer1`) is planned
  as an aggregate over a window. Its bag lists each member of a partition
  once, and the value is of the partition's tuples whose key compares with
  the object's:

  ```
  let bag1 = read FillUp list vehicle (id), self (id), odometer
  ... max of Odometer2 in bag1 where Vehicle is vehicle.id, Odometer2 < odometer
  ```

  A backend sorts a partition's tuples by the key once, with the aggregate
  of every run of them from either end (`ORMWindow`), and answers each
  object by a binary search: O(m log m) for a vehicle of m fill-ups, not
  O(m²). The shape: one to-many on the way from the group to the node
  aggregated (its node the member, its parent the partition, reached from
  the group through to-ones); the member's own steps only to its
  attributes, with conditions on values; and one of them compared (<, <=,
  >, >=) with an attribute reached from the group through to-ones. Also:
  - **two bounds** on one key, a range ("since the one before, up to this
    one": `Odometer3 > Previous, Odometer3 <= odometer`), the key's nodes
    one object by their label; counts, totals and averages come from
    running sums, the greatest and least from a sparse table;
  - **a bound computed**: a value node of the group, itself a window
    perhaps (`Previous`);
  - **a key or value computed** of the member's attributes alone (`Later
    = Odometer2 + 500 < Odometer1`), a column of the bag;
  - **an equality** with what the group has (`Litres2 = Litres1`): within
    the partition, the window of the tuples of the object's value
    (`where Vehicle is vehicle.id, Litres2 is litres, Odometer2 <
    odometer`); also a node the same object as one of the group's, by its
    label (`is in DistanceUnit1`), a to-one by what identifies it
    (`DistanceUnit1 is mileageDistanceUnit.code`);
  - **down subtypes**: a member reached as its supertype and taken down
    to a subtype by links alone (`Record is of that Vehicle`, `is Event`,
    `is FillUp2`), the bag the subtype's; through a subtype defined by
    what it is said to be and absorbed (`is MeteredEvent`, an Event that
    was at some Usage: the Event's link down and its Usage said to be
    there), what that says a condition of the bag (`mileageQuantity is
    set`);
  - **through what is absorbed**: the member's attributes through an
    object type absorbed into it (`was at Distance2`, `has Quantity2`:
    `mileageQuantity`), and a unary of it a condition (`filled the
    tank`).

  Any other shape is the whole query's bag, as before.
- **An existence with an inequality is a window's count.** A step to
  such a member ("some earlier fill-up of the vehicle"), whose nodes are
  listed nowhere and used by nothing computed, is the window's count
  above none (none under a not), planned for the nearest node above that
  reaches the partition and the attribute compared through to-ones:
  `count of FillUp2 in bag1 where Vehicle is vehicle.id, Odometer2 <
  odometer > 0`. Not a subquery the store runs for each row.
- **A window is made once in a run.** Its partition is the same for every
  batch (every page) whose objects are of it: a batch reads only the
  partitions not yet made.
- **What names nothing bound before it is asked once.** Of an `all`, a
  conjunct naming none of the variables the conjuncts before it bind
  ("some fill-up of the vehicle has a volume", beside "some earlier
  full one") is worked out once for the object and added to each way
  they bind, not asked again for each.
- **An equality is a lookup.** An exists (a count, an aggregate) over a
  collection, with a conjunct `x.key = v` whose v names nothing the
  condition binds, takes its members from an index of the collection by
  the key, made once for the collection's owner, rather than trying each
  ("the fill-up of this vehicle at the previous odometer"); the key may be
  a subtype's (`x.(Event).(FillUp).odometer`), and a member not of it is
  in no index. What the index finds is still asked the whole condition.
  Both backends: the service's runner indexes the collection a graft
  gave, once in the run.

"The one before" at 100,000 fill-ups (100 to a vehicle) went from 480 s to
5 s with these, and one vehicle of 3,000 fill-ups from 76 s to 0.17 s:
linear both in the vehicles and in a vehicle's fill-ups.

## The interpreter: running a plan against Core Data

Some plans cannot be one fetch request, so `ORMQueryInterpreter` runs them.
It reads incrementally: `-cursorForPlan:inContext:error:` gives a cursor whose
`-nextPage:error:` returns the next objects and the rows they make.

The rows are a result set: a sequence of tuples, a value per ticked node, and
no tuple twice, across pages too.
- **A tuple per way the conditions are met.** A node reached through a `some`
  lists the members that meet its conditions, and only those. "Who speaks
  Latin, and the language" lists Latin, not every language they speak.
- **Each alternative of an `or`.** A node one alternative binds is empty in
  the tuples of another.
- **Each value of a `maybe`.** A maybe step lists each object its path
  reaches that meets the conditions below it, or none: an outer join. It
  never leaves an object out.

A query whose objects are many, or slow to check, is read only as far as
the caller asks. `-executePlan:inContext:error:` reads every page.
- **What the SQLite store can say** becomes the fetch's predicate. The fetch
  is read in slices (`fetchLimit`), in the plan's order and then the
  entity's key. Each slice starts after the last one's key, or at
  `fetchOffset` for an entity without one ([CURSORS.md](CURSORS.md)).
- **What it cannot say** is checked on each slice as it comes:
  - an aggregate of the members meeting conditions;
  - an aggregate of a bag (a for-clause, or one compared with another);
  - a subquery over objects bound outside the fetch.

  The interpreter evaluates the plan's own conditions there, by key-value
  coding.
- **Joins:** a join with a set (`in join1`) is said in the predicate when
  three things hold:
  - its plan is the store's to say entirely;
  - it reads from nothing of this plan;
  - it finds few objects (`joinPrefetchLimit`, 1000).

  Then they are fetched once, and their values put in its place, wherever the
  join is, inside a `not`, an `or` or a subquery too. Otherwise, where the
  join's parts are the object read's, or those of the members a `some` or a
  `maybe` binds of its collections (a record's currency, for each of a
  vehicle's records), the joined objects with a batch's parts are read once
  for the batch, and each object is checked against them. Every join of the
  same joined plan is then read so at once, so each must be equal to the
  same parts of it. Else each object is probed: the joined plan is run with that
  object's values, and stops at the first object found. A join over a
  large table never loads the table.
- **Maybes no one needs** are left out of a plan: a `maybe` (or an optional
  join) whose variable, and every one under it, nothing else names, neither
  the rest of the condition nor what the plan lists or sorts by. A maybe
  holds with a member or none, so the rows are the same, without its read.
  A bag is planned from the whole query, so this is what keeps a bag to the
  joins its value is of (CostsByMonth's exchange rates: two of eight). Only
  through ands and what a some, a maybe or a join asks of its member; under
  a `not`, an `or` or a count, it stays.
- **The same read once:** a query's bags, its joins and its rows often fetch
  the same objects (CostsByMonth's vehicles, for the rows and two bags). In
  one page of a query, a fetch that asks the same as one before (entity,
  predicate, order, offset, limit) is given what that one fetched, not
  asked of the store again. A query only reads, so nothing changes between.
- **Correlated joins:** a joined plan may name what the plan it is in reached:
  - its object read, as a parameter (`o1`) the join binds;
  - the variables bound where the join is.

  Such a join is read for each batch without what depends on them, and what
  does is asked of each object, with those bound.

Values go into predicates as arguments, never as text. `-programForPlan:error:`
says what it will do:

```
fetch Branch where employees.@sum.salary.usd > 1000000
sorted by nr descending
```

| The plan | Core Data |
| --- | --- |
| a path | a key path; from a variable: `$x1.city` |
| `some C as x1 has ...` | `SUBQUERY(C, $x1, ...).@count > 0` |
| `number of C ... > n` | `C.@count > n`, `SUBQUERY(...).@count > n` |
| `sum of x1.v over C` | `C.@sum.v`; with `having`, on the objects fetched (`keep those where ...`) |
| `is a Professor` | `entity IN {Professor and its subentities}`: the entities themselves, which a SQLite store asks of its entity column, inside a SUBQUERY too |
| `is` | `==` |
| `is among` a trail | `ANY $x2.isOwnedByEmployees == SELF`: back along the inverses, which the SQLite store says in SQL |
| `... in join1` | the set fetched first: `join1: fetch Branch where nr == 52` |

## Joins through absorbed object types

An object type absorbed as its identifier's value (a mapping's
`AbsorbIdentifierTypes`: a currency kept as its code) is an attribute; a
step from it to a fact type kept as an entity of its own is a join on that
value, each such object bound, optional for a maybe
(`was worth Factor in Currency2 on Date` from a cost's currency: the rates
whose base currency is the cost's code).


By default the mapping absorbs a value-like composite, such as City or Address,
into the entities that use it, and its parts become their attributes. Going
through it is then a join on those parts' values, as the paper's SQL S1 joins
Employee and Branch on city name, state code and country. No relationship
connects the two entities, so the plan defines the joined set and compares
the parts with its objects'. A listed absorbed node is listed by all its
identifying values, in its reference scheme's order, a part absorbed in turn
by its own, and an entity among them by its identifier: a City as its name,
its state's country and its state's code.

```
Employee (shown)                 let join1 = read Branch where nr = 52
  + lives in City                read Employee
    + is location of Branch = 52 where cityCityname = cityCityname, cityStateStatecode = ...,
                                   cityStateCountry = cityStateCountry in join1
```

The interpreter fetches branch 52 first, then the employees whose parts equal
one of its objects'. Where the joined plan meets a node of this one again, as
in "who heads a branch in the city they live in", the join depends on each
employee:

```
let join1(o1) = read Branch where employee is o1
read Employee
where cityCityname = cityCityname, ... in join1 (o1 is this)
```

For each batch of employees, the interpreter reads the branches in their
cities once, and asks which one each employee heads, with `o1` bound to it. ODataKit's service has no `$root`, so the OData backend
also makes the join a request of its own. The query is the same however City
is mapped. As an entity it is a relationship and one fetch; absorbed, it is
two. This is ConQuer's semantic stability.

## Examples, from the paper

The tests (`ORMQueryTests.m`) build the paper's Figure 1 schema and these
queries, and check each plan. The interpreter runs them against a SQLite
store on both platforms; ODataKit's service is checked on macOS. Both return
the same rows.

```
Q1 Employee (shown)                 read Employee
     + lives in City                where some city.branches as x1 has x1.nr = 52
       + is location of Branch = 52

Q2 Employee (shown)                 read Employee
     + drives Car                   where some cars and branch is set
     + works for Branch (shown)     list self (nr), branch (nr)

Q3 USbranch (shown)                 read USbranch
     + not achieved Rank = 1        where not (some uSbranchAchievedRankInYears as x1 has
         in Year < 1998               (x1.rank.nr = 1 and x1.year.ad < 1998))
     + is Branch                      and employee.employeeName is set
       + is headed by Employee
         + has EmployeeName (shown)
         + maybe drives Car (shown)

Q5 Employee (shown)                 read Employee
     + owns Car1                    where some ownsCars and not (number of cars as x2
     + not drives Car1                having x2 is among ownsCars > 1)
       + count(Car1) > 1
```

## Where queries live

Queries live in the `.orm`, in ORMKit's own namespace, beside the Core Data
mappings. Every change goes through the editor (`ORMQueryEditor`), so
a query is undone with the model. **Save a Copy for NORMA** leaves them out:

```xml
<ormq:Queries xmlns:ormq="http://schemas.ormkit.org/2026-10/Queries">
  <ormq:Query id="_..." Name="Q1">
    <ormq:Node id="_..." ref="_Employee" Projected="true">
      <ormq:Step id="_..." ref="_lives in" Role="_Employee's role">
        <ormq:Node id="_..." Role="_City's role">
          <ormq:Step ... Operator="Not" Count=">" CountValue="1"> ...
```

A value node is an `ormq:Value` child of its node, its expression by node
ids (`Expression="subtract(#_q2, #_q1)"`): see
[EXPRESSIONS.md](EXPRESSIONS.md#in-the-file).

A query may be a constraint or a calculation instead of a list
(`Kind="Constraint"`, `Kind="Calculation" Function="Total" Of="_node"`):
see [RULES.md](RULES.md).

If a fact type the query uses is deleted, the query is incomplete: the steps
through it are left out, and the plan notes it.

`ormtool query model.orm [name] [mapping]` prints each query's outline, its
FORML, its OData request, its plan, and how the interpreter runs it.

## In the designer

**Query ▸ Queries…** (⌥⌘Y) opens the document's queries. **New Query from
Selection** (⇧⌥⌘Y) starts one at the object type selected on the diagram. As
in ConQuer's ActiveQuery:
- you pick a node in the outline;
- the fact types its object type plays in are listed, each read from that
  role ("lives in City", "is headed by Employee");
- double-clicking one adds the step.

Under the outline:
- the selected object type: whether it is listed, its condition, its label,
  and whether its steps are alternatives. A condition's value that names
  another labelled node of the same type ("Country1") compares the two;
- the selected step: and, not or maybe, and its count.

The FORML, the OData request, and the plan with how the interpreter runs it
(from the document's first mapping, or the defaults) follow every change, each
in a tab. Changes undo with the model.

The Results tab runs the query against the model's sample population, in a
store of the mapping, and shows its rows. **Make Up a Population** (or
**Query ▸ Make Up a Sample Population**) gives a model without one a
population that meets its constraints ([POPULATIONS.md](POPULATIONS.md)).

**Build from the diagram** builds paths as NORMA does, by clicking role
boxes on the canvas. Each role box clicked adds a step from the node
selected through its fact type. It enters by a role the node's object type
plays, and selects the node of the role clicked, so the next click goes on
from there. With no query yet, clicking an object type starts one from it.

**Kind** makes the query a constraint, whose rows are its violations, or a
calculation of a node's values for each object of its root type, with its
**Function** and the node it is **of** ([RULES.md](RULES.md)).

## Not done yet

- **An absorbed object type met again out of scope:** its parts are
  compared only where both occurrences are in scope. Out of scope, the label
  is dropped, with a note.
- **An aggregate whose group is absorbed** (no object of its own) is noted
  and left out: its bag's rows have nothing to group by.
- **What a page does not name is read whole:** a bag whose group is below
  a to-many, and an OData join whose pairs come from a lambda's variable
  ([ODATA.md](ODATA.md#not-done-yet)).
- **The rows given so far are kept** so that none is given twice, with two
  exceptions ([CURSORS.md](CURSORS.md)):
  - when the rows list the object read: no row of one object can be
    another's, and nothing is kept between objects;
  - when the rows come in their own order: equal rows come together, and
    only the last is kept. They do when a prefix of the order says what the
    rows are, and the rows say it. A listed object's identifier says what
    is reached from it through to-ones. A plan with no sorts of its own
    is ordered by what it lists, where it can be.
- Inferring the path between two object types picked at once
  (ActiveQuery's point-to-point queries), rather than clicking each role
  on the way. (Queries other queries use, ConQuer-II's macros, are
  derivations: [DERIVATION.md](DERIVATION.md).)
