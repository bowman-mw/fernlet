// DomainCoreExport.swift
// The bare tokens that small targets link without this module (`FernletDomainCore`) are part of the
// domain model for everyone else: re-exporting them here keeps `import FernletDomainModel` the one
// import the app and every other module write, with every name where it was.

@_exported import FernletDomainCore
// The few words a small target draws (`FernletDomainWords`: a lift's tempo, the six moods) are re-exported the same
// way, with their own string catalog.
@_exported import FernletDomainWords
// The two wire formats a Messages card carries (`FernletDomainWire`: the coach plan and the shared recipe, as stored
// and encoded) are re-exported the same way; what reads a catalogue or draws words for them is here, as extensions.
@_exported import FernletDomainWire
