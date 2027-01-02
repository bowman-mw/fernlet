# ``FernletExchange``

The half of the portable exchange core that reads the domain model: a packet built from a saved recipe, a planned workout or a finished one, and what a shared workout's lines ask the exercise catalogue.

## Overview

The packets, the `MSMessage.url` envelope, the file attachment and the App Group catalog and inboxes
are in `FernletExchangeWire`, which this module re-exports (`@_exported import FernletExchangeWire`).
So `import FernletExchange` names everything it named before the two were split (2027-01-01), and the
app, `FernletCoachLink` and the Coach app did not change an import. Read that module's page for the
wire formats, their versions and their limits.

The split exists for the Messages extension. A Swift binary keeps every type and protocol conformance
of each module it links, so an appex that linked `FernletDomainModel` carried all of it, about 5 MB a
slice. The extension now links `FernletExchangeWire` over `FernletDomainWire`, and this module holds
what only a process with the domain model can do:

- ``ExchangeRecipePayloadBuilder`` turns a `RecipeDefinition` and its `FoodItem`s into the
  `fernlet.recipe` payload, in the form every build reads and in the form with the multipart partition.
- `RecipeExchangePacket.init(recipe:foodItems:includesNotes:recipes:)` builds that payload and hands it
  to the wire module's initializer, which strips, versions and hashes it exactly as before.
- `ExchangeWorkoutPlanBuilder.finishedPlan(id:name:isActivity:lines:)` and
  `ExchangeWorkoutPlanBuilder.oneDayPlan(from:dayKey:)` build the one-day plan a shared workout travels as.
- `ExchangeWorkoutLine.withoutWeights(_:)`, `WorkoutPlanExchangePacket.sharedWorkout` and
  `WorkoutPlanExchangePacket.planWithoutLineWeights` take the weights out of a shared workout's lines.
  A bare number after an exercise's own name is part of the name, and only the exercise catalogue
  knows the names, so these ask `WorkoutExerciseCatalog`. The wire module's forms take that answer as
  a parameter.

The rule of the wire module holds here too: **a packet carries data, never a decision.** Nothing in
this module opens a repository, applies a collision policy or saves anything. It must never depend on
a store, sync, HealthKit, Proximity or a `Private*` module.

## Topics

### Building a recipe's payload

- ``ExchangeRecipePayloadBuilder``
