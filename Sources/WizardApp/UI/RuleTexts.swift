import Foundation
#if canImport(WizardDomain)
import WizardDomain
#endif

/// Names and explanations of rules, shared by the rules editor, the rulebook and the game screens.
enum RuleTexts {
  // MARK: - Presets

  static func title(of preset: GameRulesPreset) -> String {
    switch preset {
    case .classic:
      return AppText.string("UI.Rules.Preset.Classic", fallback: "Classic")
    case .tournament:
      return AppText.string("UI.Rules.Preset.Tournament", fallback: "Tournament")
    case .anniversary:
      return AppText.string("UI.Rules.Preset.Anniversary", fallback: "Anniversary")
    case .maximus:
      return AppText.string("UI.Rules.Preset.Maximus", fallback: "Maximus")
    }
  }

  static func detail(of preset: GameRulesPreset, playerCount: Int) -> String {
    let rounds = preset.rules.length.handSizes(playerCount: playerCount).count
    switch preset {
    case .classic:
      return AppText.format("UI.Rules.Preset.Classic.Detail", fallback: "%lld rounds, any total", rounds)
    case .tournament:
      return AppText.format("UI.Rules.Preset.Tournament.Detail", fallback: "%lld rounds, ±1 rule", rounds)
    case .anniversary:
      return AppText.format(
        "UI.Rules.Preset.Anniversary.Detail",
        fallback: "%1$lld rounds, ±1 rule, %2$lld special cards",
        rounds,
        preset.rules.specialCards.count
      )
    case .maximus:
      return AppText.format("UI.Rules.Preset.Maximus.Detail", fallback: "%lld rounds, every card dealt", rounds)
    }
  }

  static func glyph(of preset: GameRulesPreset) -> String {
    switch preset {
    case .classic:
      return "games"
    case .tournament:
      return "trophy"
    case .anniversary:
      return "bomb"
    case .maximus:
      return "flame"
    }
  }

  // MARK: - Single rules

  static func title(of rule: BetSumRule) -> String {
    switch rule {
    case .any:
      return AppText.string("UI.Rules.BetSum.Any", fallback: "Any total")
    case .neverEven:
      return AppText.string("UI.Rules.BetSum.NeverEven", fallback: "±1 rule")
    case .leadingDealer:
      return AppText.string("UI.Rules.BetSum.LeadingDealer", fallback: "Canadian")
    }
  }

  static func explanation(of rule: BetSumRule) -> String {
    switch rule {
    case .any:
      return AppText.string("UI.Rules.BetSum.Any.Explanation", fallback: "The bets may add up to anything.")
    case .neverEven:
      return AppText.string(
        "UI.Rules.BetSum.NeverEven.Explanation",
        fallback: "All bets together may never equal the number of tricks. Someone always misses."
      )
    case .leadingDealer:
      return AppText.string(
        "UI.Rules.BetSum.LeadingDealer.Explanation",
        fallback: "Only a dealer who leads alone may not make the bets come out even. A bet of 0 is always fine."
      )
    }
  }

  static func title(of style: BiddingStyle) -> String {
    switch style {
    case .open:
      return AppText.string("UI.Rules.Bidding.Open", fallback: "Out loud")
    case .hidden:
      return AppText.string("UI.Rules.Bidding.Hidden", fallback: "Revealed together")
    case .secret:
      return AppText.string("UI.Rules.Bidding.Secret", fallback: "Secret to the end")
    }
  }

  static func explanation(of style: BiddingStyle) -> String {
    switch style {
    case .open:
      return AppText.string("UI.Rules.Bidding.Open.Explanation", fallback: "In turn, starting left of the dealer.")
    case .hidden:
      return AppText.string(
        "UI.Rules.Bidding.Hidden.Explanation",
        fallback: "Everyone bets in secret. The bets are revealed before the first trick, so the bet total is free."
      )
    case .secret:
      return AppText.string(
        "UI.Rules.Bidding.Secret.Explanation",
        fallback: "Nobody sees a bet until all tricks are played, so the bet total is free."
      )
    }
  }

  static func title(of length: GameLength) -> String {
    switch length {
    case .classic:
      return AppText.string("UI.Rules.Preset.Classic", fallback: "Classic")
    case .tournament:
      return AppText.string("UI.Rules.Preset.Tournament", fallback: "Tournament")
    case .maximus:
      return AppText.string("UI.Rules.Preset.Maximus", fallback: "Maximus")
    case .short:
      return AppText.string("UI.Rules.Length.Short", fallback: "Short")
    }
  }

  /// "1 · 3 · 5 cards"
  static func handSizes(of length: GameLength, playerCount: Int) -> String {
    let sizes = length.handSizes(playerCount: playerCount)
    if let first = sizes.first, sizes.allSatisfy({ $0 == first }) {
      return AppText.format("UI.Rules.HandSizes.Constant", fallback: "%lld cards every round", first)
    }
    if sizes.count > 6, let first = sizes.first, let last = sizes.last, sizes == Array(first...last) {
      return AppText.format("UI.Rules.HandSizes.Range", fallback: "%1$lld, %2$lld, %3$lld … %4$lld cards",
                            sizes[0], sizes[1], sizes[2], last)
    }
    let list = sizes.map(String.init).joined(separator: " · ")
    return AppText.format("UI.Rules.HandSizes.List", fallback: "%@ cards", list)
  }

  static func roundCount(_ count: Int) -> String {
    AppText.format("UI.Rules.RoundCount", fallback: "%lld rounds", count)
  }

  /// One line with everything that matters: "±1 rule · Out loud · 10 rounds · 9 special cards".
  static func summary(of rules: GameRules, playerCount: Int) -> String {
    var parts: [String] = []
    if rules.bidding == .open {
      parts.append(title(of: rules.betSumRule))
    }
    parts.append(title(of: rules.bidding))
    parts.append(roundCount(rules.length.handSizes(playerCount: playerCount).count))
    parts.append(specialCardCount(rules.specialCards.count))
    if rules.foresight {
      parts.append(AppText.string("UI.Rules.Foresight.Title", fallback: "Foresight"))
    }
    return parts.joined(separator: " · ")
  }

  static func specialCardCount(_ count: Int) -> String {
    switch count {
    case 0:
      return AppText.string("UI.Rules.SpecialCards.Count.None", fallback: "No special cards")
    case 1:
      return AppText.string("UI.Rules.SpecialCards.Count.One", fallback: "1 special card")
    default:
      return AppText.format("UI.Rules.SpecialCards.Count.Many", fallback: "%lld special cards", count)
    }
  }

  // MARK: - Special cards

  static func title(of card: SpecialCard) -> String {
    switch card {
    case .dragon:
      return AppText.string("UI.Card.Dragon", fallback: "Dragon")
    case .fairy:
      return AppText.string("UI.Card.Fairy", fallback: "Fairy")
    case .bomb:
      return AppText.string("UI.Card.Bomb", fallback: "Bomb")
    case .werewolf:
      return AppText.string("UI.Card.Werewolf", fallback: "Werewolf")
    case .juggler:
      return AppText.string("UI.Card.Juggler", fallback: "Juggler")
    case .cloud:
      return AppText.string("UI.Card.Cloud", fallback: "Cloud")
    case .shapeshifter:
      return AppText.string("UI.Card.Shapeshifter", fallback: "Changeling")
    case .witch:
      return AppText.string("UI.Card.Witch", fallback: "Witch")
    case .vampire:
      return AppText.string("UI.Card.Vampire", fallback: "Vampire")
    }
  }

  static func explanation(of card: SpecialCard) -> String {
    switch card {
    case .dragon:
      return AppText.string(
        "UI.Card.Dragon.Explanation",
        fallback: "Beats everything, Wizards too. Only the Fairy is stronger when both are in one trick."
      )
    case .fairy:
      return AppText.string(
        "UI.Card.Fairy.Explanation",
        fallback: "The lowest card of all. In a trick with the Dragon, the Fairy wins."
      )
    case .bomb:
      return AppText.string(
        "UI.Card.Bomb.Explanation",
        fallback: "Nobody wins the trick. The round has one trick less."
      )
    case .werewolf:
      return AppText.string(
        "UI.Card.Werewolf.Explanation",
        fallback: "Before the bets, swap it for the trump card and name a new trump suit or none."
      )
    case .juggler:
      return AppText.string(
        "UI.Card.Juggler.Explanation",
        fallback: "Counts as a 7½ in a suit you name. After the trick everyone passes one card to the left."
      )
    case .cloud:
      return AppText.string(
        "UI.Card.Cloud.Explanation",
        fallback: "Counts as a 9¾ in a suit you name. Whoever wins the trick changes their own bet by one."
      )
    case .shapeshifter:
      return AppText.string(
        "UI.Card.Shapeshifter.Explanation",
        fallback: "You decide when playing it: Wizard or Jester."
      )
    case .witch:
      return AppText.string(
        "UI.Card.Witch.Explanation",
        fallback: "After the trick, lay down a card from your hand and take any card of the trick for it."
      )
    case .vampire:
      return AppText.string(
        "UI.Card.Vampire.Explanation",
        fallback: "Becomes a copy of the card that was turned up for trump."
      )
    }
  }

  // MARK: - Broken rules

  static func failure(of constraint: Constraint) -> String {
    switch constraint {
    case .game(let rule):
      return AppText.string(rule.showOnFailureKey, fallback: rule.showOnFailure)
    case .round(let rule):
      return AppText.string(rule.showOnFailureKey, fallback: rule.showOnFailure)
    }
  }
}

extension SpecialCard {
  var assetName: String { "card.\(rawValue)" }
}
