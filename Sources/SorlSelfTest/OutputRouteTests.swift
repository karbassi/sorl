import Testing
@testable import SorlCore

@Suite struct OutputRouteTests {
    @Test func pausesWhenTheDeviceBeingLeftWentAway() {
        #expect(OutputRoute.shouldPause(isPlaying: true, previous: 80, current: 72, previousStillPresent: false))
    }

    @Test func keepsPlayingWhenTheOldDeviceIsStillThere() {
        #expect(!OutputRoute.shouldPause(isPlaying: true, previous: 72, current: 80, previousStillPresent: true))
    }

    @Test func ignoresNoOpsAndUnknowns() {
        #expect(!OutputRoute.shouldPause(isPlaying: false, previous: 80, current: 72, previousStillPresent: false))
        #expect(!OutputRoute.shouldPause(isPlaying: true, previous: 80, current: 80, previousStillPresent: false))
        #expect(!OutputRoute.shouldPause(isPlaying: true, previous: 0, current: 72, previousStillPresent: false))
    }

    @Test func dataSourceCodesMatchCoreAudio() {
        #expect(OutputRoute.headphones == 0x6864_706E)
        #expect(OutputRoute.internalSpeakers == 0x6973_706B)
    }

    @Test func pausesWhenWiredHeadphonesAreUnplugged() {
        #expect(OutputRoute.shouldPause(isPlaying: true, fromDataSource: OutputRoute.headphones, toDataSource: OutputRoute.internalSpeakers))
    }

    @Test func keepsPlayingOnOtherDataSourceChanges() {
        #expect(!OutputRoute.shouldPause(isPlaying: true, fromDataSource: OutputRoute.internalSpeakers, toDataSource: OutputRoute.headphones))
        #expect(!OutputRoute.shouldPause(isPlaying: false, fromDataSource: OutputRoute.headphones, toDataSource: OutputRoute.internalSpeakers))
        #expect(!OutputRoute.shouldPause(isPlaying: true, fromDataSource: OutputRoute.headphones, toDataSource: OutputRoute.fourCC("line")))
    }
}
