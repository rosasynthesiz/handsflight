import Foundation
import HandsCore
import Testing
@testable import HandsRules

// Said long after the last task: which commands are clearly for a computer, and which could be said to a person in the room?
// Those go to the brain as words alone first. All of them have the form of a command.

private let toComputer = """
    make it bigger|make this red|close this tab|open a new tab|delete this line|turn the volume up|send this mail|save the file|rename this folder|scroll down to the end
    select all the text|copy that paragraph|paste it here|move it to the left|make the font smaller|change the colour to blue|zoom in a bit|play the next song|go back to the last page|reply to this email
    add a new slide|insert a table here|undo the last change|type hello world|create a new folder on the desktop|open the second link|put the title in the middle|make the text bold|delete the last three rows|download this picture
    turn on dark mode|open the settings|mute the sound|show the downloads|search for flights to Berlin|write a note that says buy milk|font ah perusa aakku|இந்த ஃபைலை அழி|indha tab ah mudu|அடுத்த பாட்டு போடு
    """
private let toPerson = """
    close the door behind you|send me the photo tomorrow|put the milk in the fridge|open the window please, it's hot|turn off the lights in the kitchen|pick up the kids at four|book a table for dinner|clear the table|make some tea for us|add more salt
    show me your homework|write your name on the paper|read her a story|play outside with your brother|turn left at the next light|go to bed now|look at this|watch the baby|put it in the bag|move your car
    open your mouth|close your eyes|order a pizza|cancel the dinner on Friday|check the oven|start the washing machine|run to the shop and get bread|find my keys|put your phone away|send him the money
    message me when you are home|delete that photo of me|turn the music down, the baby sleeps|change your shirt|press the button for the lift|empty the trash before you go|pick it up|put it down there|கதவை மூடு|எனக்கு ஒரு காபி போடு
    """
private func list(_ s: String) -> [String] { s.split(whereSeparator: { $0 == "|" || $0 == "\n" }).map { $0.trimmingCharacters(in: .whitespaces) } }

private let reflex = CommandReflex(apps: ["Safari", "Notes", "Mail", "Finder"])
/// What the loop does with the words: a simple command, or a request for a computer, goes to work at once.
private func goesStraight(_ s: String) -> Bool {
    reflex.match(s, isFinal: true, map: nil) != .none || (reflex.address(s) == .request && reflex.isForComputer(s, isFinal: true))
}

@Test func wordsForAComputerAndForAPerson() {
    let computer = list(toComputer), person = list(toPerson)
    #expect(computer.count == 40 && person.count == 40)
    for s in computer + person { #expect(reflex.address(s) == .request, "\(s) has no form of a command, so it proves nothing") }
    let slow = computer.filter { !goesStraight($0) }, leaks = person.filter(goesStraight)
    print("FOR COMPUTER: \(slow.count) of 40 judged first: \(slow); FOR A PERSON: \(leaks.count) of 40 sent at once: \(leaks)")
    // One of them is only slower. The other would send a picture of the screen.
    #expect(slow.count <= 2 && leaks.isEmpty)
}

/// Half a sentence: what follows could be "to your mother".
@Test func halfASentenceMustNameItsThing() {
    for s in ["send it", "close this", "print that", "delete those"] { #expect(reflex.isForComputer(s, isFinal: true) && !reflex.isForComputer(s, isFinal: false), "\(s)") }
    for s in ["make it bigger", "close this tab", "make this red"] { #expect(reflex.isForComputer(s, isFinal: false), "\(s)") }
}

@Test func namesNextToAThing() {
    for s in ["Switch to the Privacy tab.", "set the font to Menlo", "Change the font to Arial."] { #expect(reflex.isForComputer(s, isFinal: true), "\(s)") }
    for s in ["show Maya the video", "Open the door for Maya.", "Close it. Maya is asleep.", "turn the page"] { #expect(!reflex.isForComputer(s, isFinal: true), "\(s)") }
}
