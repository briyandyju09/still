import Foundation

/// Daily reflective prompts. Rotates by day so the same prompt shows all day.
enum MurmurPrompts {
    static let all: [String] = [
        "What took most of your attention today, and did it deserve it?",
        "Where did you reach for your phone without meaning to?",
        "What's one thing you'd do differently if today happened again?",
        "What are you avoiding right now, and what's the smallest first step?",
        "What did you learn today that you want to remember in a year?",
        "When did you feel most like yourself today?",
        "What drained you today? What gave you energy?",
        "What's on your mind that you haven't said out loud yet?",
        "Name three small things you're grateful for right now.",
        "What would a calm, focused version of tomorrow look like?",
        "What did boredom feel like today, and what came out of it?",
        "Who did you think about today? Is there something you want to tell them?",
        "What's one worry you can hand over tonight?",
        "Where did you see God at work today, even in something small?",
        "What is a verse or line that stayed with you this week? Why that one?",
        "What do you want to pray about, honestly, without polishing it?",
        "Where do you need patience right now, with others or yourself?",
        "What does rest look like for you this week?",
        "What's the one thing that would make tomorrow a good day?",
        "What did you finish today? Give yourself credit for it.",
        "What are you trying to prove, and to whom?",
        "What would you do with an extra free hour tomorrow, no screens allowed?",
        "Which deadline is quietly stressing you out? Talk it through.",
        "What did you study today, and what still feels fuzzy?",
        "What did you notice today that you'd have missed while scrolling?",
        "What's a conversation from today worth replaying?",
        "What are you hoping for in the next few months?",
        "When were you kind today? When could you have been kinder?",
        "What fear is louder than it should be right now?",
        "What does 'enough' look like for you today?",
        "What's something you changed your mind about recently?",
        "What would you tell a friend who had your exact day?",
        "Where did you feel pulled between what's urgent and what matters?",
        "What did silence or stillness teach you today?",
        "What are you thankful to God for that you usually take for granted?",
        "What habit is quietly getting stronger? Which one is slipping?",
        "Describe the best ten minutes of your day.",
        "What would make this detox worth it, a few months from now?",
        "What do you need to forgive, or ask forgiveness for?",
        "What are you building, slowly, that nobody sees yet?",
        "If today had a title, what would it be?",
        "What's one thing you can let go of before you sleep?"
    ]

    static func today(_ date: Date = Date()) -> String {
        let n = Day.ordinal(date)
        let i = ((n % all.count) + all.count) % all.count
        return all[i]
    }
}
