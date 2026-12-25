class_name StationTexts
extends RefCounted
## Every line the stations (stove, gramophone, tea corner) say to the player, in one place, so that the wording and
## the names of the keys can be read and changed together (play test with Eda, F8c: "sjednotit ovládání").
##
## The grammar they share:
## - a key and what it does: "[LTM] Vzít konev"; a drag says so after the key: "[LTM] Táhni: otevřít dvířka";
## - what comes next, without a key, as an order: "Pusť vodu";
## - why something does not go, as a plain sentence: "Hrnek je plný".
## The thing the next step is about wears a faint outline (`NEXT_STEP`), the thing under the pointer a strong one
## (`HILITE`).

## The outline of the thing under the pointer and of the thing the next step is about (colours before the tone
## mapper, see `ThingOutline`), with their widths in pixels of a 1080 px high picture.
const HILITE: Color = Color(1.0, 0.86, 0.48, 0.9)
const NEXT_STEP: Color = Color(1.0, 0.95, 0.80, 0.34)
const HILITE_PX: float = 2.0
const NEXT_STEP_PX: float = 1.5

const LEAVE: String = "[Esc] Odejít"
const CLICK: String = "[LTM] %s"

# --------------------------------------------------------------------------------------------
# Stove
# --------------------------------------------------------------------------------------------

const STOVE_DOOR_OPEN: String = "[LTM] Táhni: otevřít dvířka"
const STOVE_DOOR_SHUT: String = "[LTM] Táhni: zavřít dvířka"
const STOVE_STRIKE: String = "Škrtni sirkou: stiskni na krabičce a rychle táhni"
const STOVE_STROKE: String = "Táhni rychle po škrtátku"
const STOVE_MATCH_TO_PAPER: String = "Přilož sirku k papíru"
const STOVE_HOLD_MATCH: String = "Drž sirku u papíru, než chytne"
const STOVE_MATCH_BROKE: String = "Sirka se zlomila, vezmi další"
const STOVE_MATCH_OUT: String = "Sirka dohořela, škrtni další"

# --------------------------------------------------------------------------------------------
# Gramophone
# --------------------------------------------------------------------------------------------

const GRAMO_PLAYING: String = "Hraje: %s (strana %s)"
const GRAMO_FLIP: String = "[F] Otočit desku"
const GRAMO_BROWSE: String = "[Kolečko] Listovat deskami"
const GRAMO_PULL_UP: String = "Táhni nahoru"
const GRAMO_DROP_ARM: String = "Pusť raménko"
const GRAMO_INTO_SLEEVE: String = "Zasunout desku do obalu"
const GRAMO_TAKE_RECORD: String = "Vytáhnout desku „%s“ (táhni nahoru)"
const GRAMO_SLEEVE_EMPTY: String = "Obal je prázdný"
const GRAMO_PLACE: String = "Položit desku na talíř"
const GRAMO_LIFT: String = "Vzít desku z talíře"
const GRAMO_MOVE_ARM: String = "Posunout raménko (táhni)"
const GRAMO_CUE_UP: String = "Zvednout jehlu"
const GRAMO_CUE_DOWN: String = "Spustit jehlu"
const GRAMO_MOTOR_ON: String = "Roztočit talíř"
const GRAMO_MOTOR_OFF: String = "Zastavit talíř"
const GRAMO_UNPLUGGED: String = "%s (gramofon není zapojený)"
const GRAMO_TO_33: String = "Přepnout na 33 ot./min"
const GRAMO_TO_45: String = "Přepnout na 45 ot./min"
const GRAMO_VOLUME: String = "Hlasitost %d z %d (klikni nebo toč kolečkem)"
const GRAMO_LID_OPEN: String = "Otevřít víko"
const GRAMO_LID_SHUT: String = "Zavřít víko"
const GRAMO_OPEN_LID_FIRST: String = "Nejdřív otevři víko"
const GRAMO_PLATTER_FULL: String = "Na talíři už deska je"
const GRAMO_ARM_OFF_FIRST: String = "Nejdřív odsuň raménko z desky"
const GRAMO_NEEDLE_UP_FIRST: String = "Nejdřív zvedni jehlu a odsuň raménko"
## The next step towards music, by the part it is about (`RecordPlayer.next_step`).
const GRAMO_NEXT: Dictionary[String, String] = {
	"lid": "Otevři víko",
	"sleeve": "Vytáhni desku z obalu",
	"platter": "Polož desku na talíř",
	"button": "Roztoč talíř",
	"arm": "Posuň raménko nad desku",
	"cue": "Spusť jehlu",
}

# --------------------------------------------------------------------------------------------
# Tea corner
# --------------------------------------------------------------------------------------------

const TEA_LEAVE: String = "[E] Odejít"
const TEA_CARRY_AWAY: String = "[E] Odnést %s"
const TEA_KETTLE_WORD: String = "konev"
const TEA_MUG_WORD: String = "hrnek"
# Keys with a thing in the hand.
const TEA_POUR: String = "[LTM] Drž: nalít vodu"
const TEA_KETTLE_DOWN_ALT: String = "[PTM] Postavit konev"
const TEA_KETTLE_TO_SINK: String = "[LTM] Postavit pod kohoutek"
const TEA_KETTLE_TO_COUNTER: String = "[LTM] Postavit na linku"
const TEA_MUG_DOWN: String = "[LTM] Postavit hrnek"
const TEA_MUG_TO_SHELF: String = "[LTM] Postavit do police"
const TEA_BAG_IN: String = "[LTM] Dát pytlík do hrnku"
const TEA_BAG_BACK: String = "[LTM] Vrátit pytlík"
const TEA_BAG_BACK_ALT: String = "[PTM] Vrátit pytlík"
const TEA_TIDY: String = "[PTM] Uklidit čaj"
# What a click of an empty hand does (shown after the key, and on foot as the option's text).
const TEA_TAP_OFF: String = "Zastavit vodu"
const TEA_TAP_ON: String = "Pustit vodu"
const TEA_TAKE_KETTLE: String = "Vzít konev"
const TEA_DOOR_SHUT: String = "Zavřít skříňku"
const TEA_DOOR_OPEN: String = "Otevřít skříňku"
const TEA_BOX_OUT: String = "Vyndat čaj"
const TEA_TAKE_BAG: String = "Vzít pytlík"
const TEA_BOX_OPEN: String = "Otevřít krabičku"
const TEA_TAKE_MUG: String = "Vzít hrnek"
const TEA_PULL_BAG: String = "Vytáhnout pytlík"
const TEA_BAG_OUT: String = "Vyndat pytlík"
# On foot (the option's text without a key).
const TEA_FOOT_TO_SINK: String = "Postavit pod kohoutek"
const TEA_FOOT_TO_COUNTER: String = "Postavit na linku"
const TEA_FOOT_TO_SHELF: String = "Postavit do police"
# Why not.
const TEA_BAG_ALREADY: String = "V hrnku už pytlík je"
const TEA_BOX_SHUT: String = "Krabička s čajem je zavřená"
const TEA_MUG_TO_COUNTER_FIRST: String = "Nejdřív postav hrnek na linku"
const TEA_KETTLE_EMPTY: String = "Konev je prázdná"
const TEA_MUG_FULL: String = "Hrnek je plný"
const TEA_NO_FREE_MUG: String = "Na lince není volný hrnek"
const TEA_COLD_WATER: String = "Voda je studená, čaj bude studený"
# What comes next.
const TEA_STEEPING: String = "Čaj se louhuje. Až ztmavne, vytáhni pytlík"
const TEA_NEXT_BAG_IN: String = "Dej pytlík do hrnku"
const TEA_NEXT_TO_SINK: String = "Postav konev pod kohoutek"
const TEA_NEXT_TO_STOVE: String = "Odnes konev na kamna"
const TEA_NEXT_POUR: String = "Zalij čaj v hrnku"
const TEA_NEXT_TO_COUNTER: String = "Postav konev na linku"
const TEA_NEXT_CARRY_MUG: String = "Čaj je hotový, odnes si ho"
const TEA_FILLING: String = "Konev se plní…"
const TEA_NEXT_TAP: String = "Pusť vodu"
const TEA_NEXT_FILL: String = "Vezmi konev a napusť do ní vodu"
const TEA_NEXT_TAKE_MUG: String = "Čaj je hotový, vezmi si hrnek"
const TEA_NEXT_BOX_OUT: String = "Vyndej čaj ze skříňky"
const TEA_NEXT_DOOR: String = "Čaj je ve skříňce"
const TEA_NEXT_TAKE_BAG: String = "Vezmi pytlík čaje"
const TEA_NEXT_BOX_OPEN: String = "Otevři krabičku s čajem"
const TEA_NEXT_POUR_HOT: String = "Zalij čaj horkou vodou"
const TEA_NEXT_BRING_KETTLE: String = "Přines konev"
const TEA_NEXT_KETTLE_BOILS: String = "Voda se vaří, přines konev z kamen"
const TEA_WATER_HEATS: String = "Voda se hřeje na kamnech"
const TEA_STOVE_COLD: String = "V kamnech se netopí, voda se neohřeje"
