extends Node
## Global event bus. Games and the economy emit; charms (Stage 5) and juice listen.
## Every game event carries a PlayContext so listeners can read or modify the score
## (base, mult) before the payout is computed.

# --- Game events (the charm trigger list) ---
signal on_play_start(ctx: PlayContext)
signal on_symbol_landed(ctx: PlayContext, symbol: SymbolData, cell: Vector2i)
signal on_line_scored(ctx: PlayContext, line: Dictionary)
signal on_card_dealt(ctx: PlayContext, card: Variant)
signal on_bust(ctx: PlayContext)
signal on_blackjack(ctx: PlayContext)
signal on_hand_scored(ctx: PlayContext, hand: Variant)
signal on_number_hit(ctx: PlayContext, number: int)
signal on_color_hit(ctx: PlayContext, color: StringName)
signal on_payout(ctx: PlayContext)
signal on_deposit(amount: int)
signal on_round_end(summary: Dictionary)
signal on_deadline_paid(deadline: int, amount: int)
signal on_shop_reroll()

# --- Economy / run state (UI and diegetic displays listen to these) ---
signal coins_changed(value: int, delta: int)
signal banked_changed(value: int, delta: int)
signal tickets_changed(value: int, delta: int)
signal plays_changed(value: int, max_plays: int)
signal round_started(deadline: int, round_i: int)
signal deadline_started(deadline: int, target: int)
signal run_started()
signal run_failed(summary: Dictionary)
signal run_won(summary: Dictionary)

# --- Presentation ---
signal house_says(text: String, mood: StringName)
signal big_win(amount: int, ratio: float)
signal play_busy_changed(busy: bool)
signal slot_mods_changed()
## Charms bought, sold or broken (the shelves and the reels' boards listen).
signal charms_changed()
## The CURIOS stock or reroll price changed.
signal shop_changed()
## A spin package was bought: "full" or "short".
signal spins_bought(kind: String, spins: int, tickets: int)
## Short floating text for whatever the player just tapped.
signal tooltip(text: String)
