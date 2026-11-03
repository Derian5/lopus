class_name MarketState
extends RefCounted


const OFFER_COUNT := 3

var offers: Array[MarketOffer] = []
## Counts paid rerolls only: the free refresh does not increase the next price.
var reroll_count := 0
var free_reroll_used := false
## Persisted battle identity prevents resets on repeated preparation / Load.
var visit_key := ""
var next_offer_serial := 1


func to_dictionary() -> Dictionary:
	var offer_data: Array = []
	for offer in offers:
		offer_data.append(offer.to_dictionary())
	return {
		"offers": offer_data,
		"reroll_count": reroll_count,
		"free_reroll_used": free_reroll_used,
		"visit_key": visit_key,
		"next_offer_serial": next_offer_serial,
	}


static func from_dictionary(data: Dictionary) -> MarketState:
	var state := MarketState.new()
	for offer_data in data.get("offers", []):
		if offer_data is Dictionary:
			state.offers.append(MarketOffer.from_dictionary(offer_data))
	state.reroll_count = maxi(0, int(data.get("reroll_count", 0)))
	state.free_reroll_used = bool(data.get("free_reroll_used", false))
	state.visit_key = String(data.get("visit_key", ""))
	state.next_offer_serial = maxi(1, int(data.get("next_offer_serial", 1)))
	state._limit_legacy_offers()
	return state


func _limit_legacy_offers() -> void:
	if offers.size() <= OFFER_COUNT:
		return
	# Old saves had 5–7 slots. Preserve pins, keeping their positions when possible,
	# and compact out-of-range pins into the remaining three slots without RNG.
	var kept: Array[MarketOffer] = []
	for index in OFFER_COUNT:
		kept.append(offers[index])
	for index in range(OFFER_COUNT, offers.size()):
		if not offers[index].is_pinned:
			continue
		for slot in range(OFFER_COUNT - 1, -1, -1):
			if not kept[slot].is_pinned:
				kept[slot] = offers[index]
				break
	offers = kept
