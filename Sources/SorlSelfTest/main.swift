import Foundation
import Testing

let exitCode = await __swiftPMEntryPoint() as CInt
exit(exitCode)
