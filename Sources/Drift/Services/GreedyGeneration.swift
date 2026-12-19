#if canImport(FoundationModels)
import FoundationModels

@available(macOS 26.0, *)
extension GenerationOptions {
    /// Greedy sampling, the same answer every time. The macOS 27 SDK (Swift 6.4) renamed
    /// `init(sampling:)` to `init(samplingMode:)`; CI's runners still build with the macOS 26 SDK,
    /// where only the old name exists.
    static var greedy: GenerationOptions {
        #if compiler(>=6.4)
        GenerationOptions(samplingMode: .greedy)
        #else
        GenerationOptions(sampling: .greedy)
        #endif
    }
}
#endif
