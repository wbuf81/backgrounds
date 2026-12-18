import Testing
@testable import BackgroundsCore

@Test func normKeyStripsAccentsAndPunctuation() {
    #expect(normKey("Rosé Pine Dawn") == "rosepinedawn")
    #expect(normKey("SynthWave '84") == "synthwave84")
}

@Test func prettifyMatchesHTML() {
    #expect(prettify("04-ten-thousand-mountains.png") == "Ten Thousand Mountains")
    #expect(prettify("filament-6k.jpg") == "Filament")
    #expect(prettify("00-pressed-metal-monochrome.webp") == "Pressed Metal Monochrome")
    #expect(prettify("123.jpg") == "123.jpg")
}

@Test func workIDStripsSuffix() {
    #expect(workID("firewatch-6k.jpg") == "firewatch")
    #expect(workID("01-carina-nebula-complex.webp") == "01-carina-nebula-complex")
}
