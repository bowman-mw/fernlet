# ``FernletExerciseArt``

The exercise pictures and animations, shared by the Fernlet and Coach apps.

## Overview

The module is new and holds only an empty namespace enum, `FernletExerciseArt`; the
pictures and animations arrive in the following changes. It depends on `FernletFoundation`,
`FernletDomainModel` and `FernletUI`, and has its own library product so the Coach app can link it
without the umbrella `FernletKit` product.

### Position relative to the walls

On the **S3 wall**: a portable, non-walled target. It must depend on no `Private*` store, no
`AIProviders`, no `CloudKitSync`, and no module that holds HealthKit or location history.
