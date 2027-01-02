// DomainCoreExport.swift
// The bare tokens that small targets link without this module (`FernletDomainCore`) are part of the
// domain model for everyone else: re-exporting them here keeps `import FernletDomainModel` the one
// import the app and every other module write, with every name where it was.

@_exported import FernletDomainCore
