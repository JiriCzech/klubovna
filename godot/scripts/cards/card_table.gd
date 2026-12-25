class_name CardTable
extends Node3D
## The card game as it lies on the clubhouse table: cards, piles, bell, score pad, rules sheet.
##
## Presentation only. The rules live in `CardGameRules`; this node
## - shows every event of the rules as movement on the table,
## - offers the local seat the things it may touch right now (`targets()`), each one a command,
## - lets the NPC seats think (`CardGameAI`) and send their commands through the same rules.
## It knows the face of a card only while the rules told the local seat (or everybody) what it is.
##
## Played by hand: nothing here moves a card unless a seat asked the rules for it.
##
## In a network game every computer has its own table. The host's works with the real rules, a joined
## player's (`mirror`) with a `CardRulesMirror`; the seats of the other players are moved by the events
## of the rules alone. What is not in the rules (the box lying down, the lid, taking the game out and
## putting it back) goes through `net_out` and `net_in`: the host decides, every table shows it.
## Each table lays the piles, the pad and the parked box out for its own player.

## Host and solo: somebody (`asked_by`) pulled the lid off. The game must be open (`open`) when the
## signal returns, otherwise the lid goes back on.
signal open_requested
## Host and solo: somebody (`asked_by`) wants to put the game back into the box.
signal pack_requested
signal rules_sheet_requested
## Mirror: the host did not open the game for the local player, who had pulled the lid off.
signal open_refused
## Host: what the other tables must show. Mirror: a wish for the host. See `net_in`.
signal net_out(what: StringName, args: Array, except: int)

## The local player's view of the table. At rest: the whole table and the friends' faces. Zoomed in
## (mouse wheel): a narrow view from a little further over the table, to read cards and faces.
const FOCUS_FOV: float = 64.0
const ZOOM_FOV: float = 26.0
const ZOOM_LEAN_IN: float = 0.25        # fully zoomed in: how far the eye has moved towards the table centre
const ZOOM_LEAN_UP: float = 0.08        # ... and up
const ZOOM_CENTER: float = 0.6          # fully zoomed in: how far the thing under the pointer has moved to the middle of the screen (0..1)
const ZOOM_REACH: float = 0.80          # the pointer is "on the table" within this distance from its centre
const ZOOM_FAR: float = 1.7             # how far away the thing under the pointer is taken to be otherwise

const ROW_RADIUS: float = 0.44          # own cards: distance of the row from the table centre
const SLOT_STEP: float = 0.101
const ROW_SPAN: float = 0.50            # longest distance between the first and the last card centre of a row
const OVERLAP_LIFT: float = 0.0009      # cards of a squeezed row overlap; each one lies a little higher
const PILE_OFFSET: float = 0.062        # deck and discard pile: left and right of the centre
const CARD_STEP: float = 0.0003         # height one card adds to a pile
const SURFACE_GAP: float = 0.0009       # middle of a lying card above the table (half its thickness, its bow, a little air)
const PAD_SPOT: Vector2 = Vector2(0.225, 0.226)     # score pad: right and near of the centre, between the piles and the own row
const SHEET_SPOT: Vector2 = Vector2(-0.225, 0.226)  # rules sheet
const PAD_SIZE: Vector2 = Vector2(0.145, 0.200)     # score pad: width and length (it fits into the box)
const PAD_THICKNESS: float = 0.006
const SHEET_SIZE: Vector2 = Vector2(0.160, 0.180)   # rules: one page of a landscape sheet folded in half (the shape the text needs)
const SHEET_THICKNESS: float = 0.0024
const PENCIL_SPOT: Vector2 = Vector2(PAD_SPOT.x + PAD_SIZE.x * 0.5 + 0.022, PAD_SPOT.y)   # pencil: right of the pad
const PENCIL_RADIUS: float = 0.0045
const PENCIL_HALF: float = 0.072        # half its length: body 0.130 and the sharpened end 0.014
const PENCIL_TURN: float = 0.2          # at home the tip points away from the local seat, this far off straight
const PENCIL_WRITE_TILT: float = 0.61   # over the pad the tip points down by about 35 degrees ...
const PENCIL_WRITE_LIFT: float = 0.02   # ... and is this high above the pad's middle
const BOX_PARK: Vector2 = Vector2(-0.40, -0.42)     # where the open box waits, its base in the upturned lid, while the game is on the table
const BOX_FLAT_REACH: float = 0.50      # for the game the box lies down at most this far from the centre
const LID_STICK: float = 0.05           # lid drag: over the first 5 cm of the pointer the lid sticks ...
const LID_STICK_GAIN: float = 0.25      # ... and rises only by this share of the pointer
const LID_OFF: float = 0.055            # lifted this high, the lid comes off by itself
const LID_TELL_MSEC: int = 50           # network game: a pull on the lid is told to the others this often
const OPEN_WAIT_SEC: float = 4.0        # mirror: the lid goes back on when the host says nothing for this long
const DECK_LIFT_SEC: float = 0.5        # the deck from the parked box to its place on the table
const PARK_SEC: float = 0.6             # the open box to its parking place
const UNPACK_STEP: float = 0.14         # the pieces leave the box (and go back into it) one after another, this far apart
const PIECE_SEC: float = 0.38           # one piece between the box and its place on the table
const BOX_LIFT: float = 0.07            # a piece rises this high straight out of the box before it moves aside
## The rules before the eyes (play test v03): read from the paper itself, no flat panel.
const READ_LIFT_SEC: float = 0.35       # from the table to before the eyes ...
const READ_OPEN_SEC: float = 0.4        # ... then the leaflet opens
const READ_FILL: float = 0.95           # open, its nearest edges fill this share of the view's height (or width)
const READ_PAGE_TILT: float = 0.07      # open, each page leans this far (rad) towards the eyes ...
const READ_BOW: float = 0.003           # ... and its free edge curls this far towards them
const READ_FOLD_SHADE: float = 0.3      # open, the paper is this much darker right at the fold
const READ_TINT: Color = Color(1.0, 1.0, 1.0)  # paper brightness before the eyes (on the table: PAPER_DIM) ...
const READ_GLOW: float = 0.25           # ... and a little light of its own: there the lamp is behind the paper
const SHEET_SPRING: float = 0.02        # folded, the cover stands open this far (rad) at its free edge
const PAGE_STRIPS: int = 16             # a page is cut in strips along the fold, so it can bow
const PRINT_PAGE_PX: Vector2i = Vector2i(910, 1024)  # one printed page, the shape of SHEET_SIZE
const PRINT_MARGIN: float = 1.4         # page margin of the printed rules, in font sizes
const RULES_LEFT_PARAGRAPHS: int = 5    # paragraphs of the rules on the left inner page; the rest on the right
const PAPER_TILE: float = 0.045         # one tile of the paper picture covers this many metres of paper
const PAD_EDGE_TILE: float = 0.0016     # the sides of the pad show a line between sheets every half of this
## Where a seat holds the card it drew, measured from its right shoulder: x to its right, z towards
## the table, y above the table top. The local seat holds it higher, so the table view shows all of it.
const HOLD_LOCAL: Vector3 = Vector3(0.10, 0.30, 0.36)
const HOLD_FRIEND: Vector3 = Vector3(0.06, 0.21, 0.27)
## How far the local seat's card leans in the picture: 0 = upright on the screen, 1 = upright in the room.
const HOLD_LEAN: float = 0.35
## The word for each power, the same as on the cards.
const POWER_WORDS: Dictionary[CardDeck.Power, String] = {
	CardDeck.Power.PEEK_OWN: "KUK", CardDeck.Power.PEEK_OTHER: "ŠPEH", CardDeck.Power.SWAP: "VÝMĚNA",
}
const DEAL_SEC: float = 0.24
const MOVE_SEC: float = 0.42
const SHOW_SEC: float = 1.7
const LOOK_SPREAD: float = 1.18         # own cards lifted to the eyes stand this much wider apart than in the row
const BOX_REACH: float = 0.72           # the box counts as "on the table" within this radius
## The status line about swapping several equal cards at once (play test with Eda, F10c): said before the first mark,
## and what a click does once cards are marked.
const STATUS_SETS: String = "Víc stejných: označ je [PTM]"
const STATUS_ONE_MARKED: String = "Označ další stejnou kartu. Klik na označenou vymění jen ji"
const STATUS_MARKED: String = "Označené karty: %d. Klikni na jednu z nich a vymění se"

const INK: Color = Color(0.13, 0.16, 0.20)
const PAPER_DIM: Color = Color(0.714, 0.704, 0.682)  # the paper picture dimmed: the lamp hangs right above the table (the old plain 0.66, 0.635, 0.575)
const PAPER_PLAIN: Color = Color(0.925, 0.902, 0.843)  # paper when the edition has no paper picture
const PENCIL: Color = Color(0.30, 0.30, 0.33)       # what the score pad is written with
const PAD_PRINT: Color = Color(0.52, 0.58, 0.68)    # the printed lines of the score pad
const TEXT_PIXEL: float = 0.0004        # one font pixel of the texts on the table, in metres
const WINNER: Color = Color(0.76, 0.15, 0.13)
## Outline colours as they enter the tone mapper (above 1 = brighter than white paper under the lamp).
const HILITE: Color = Color(1.5, 1.1, 0.45)             # thin outline of what the pointer is on
const SELECTED: Color = Color(0.35, 0.95, 1.7)          # ... and of the marked or selected cards
const HILITE_PX: float = 2.0            # line width in pixels of a 1080 px high picture
const SELECTED_PX: float = 2.4
## The pointer on a marked or selected own card: the mark's colour, brighter and wider, so the card
## still reads as marked (v10 play test).
const MARK_HOVER: Color = Color(0.75, 1.55, 2.5)
const MARK_HOVER_PX: float = 3.2
## A marked own card and the one selected for a swap lie this much higher, rising or settling back in
## MARK_SEC; not in a squeezed row, where the cards lie over each other and a lifted card would cover
## its neighbours.
const MARK_LIFT: float = 0.018
const MARK_SEC: float = 0.12
## A page of the rules leaflet. Its mesh runs from the fold (x 0) to the free edge (x page_width);
## `bow` curls the free edge along the page's up side, `fold_shade` darkens the paper by the fold.
const PAGE_SHADER: String = """shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D print_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 print_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float page_width = 0.16;
uniform float bow = 0.0;
uniform float fold_shade = 0.0;
uniform vec4 tint : source_color = vec4(1.0);
uniform float glow = 0.0;

varying float along;

void vertex() {
	along = clamp(VERTEX.x / page_width, 0.0, 1.0);
	float slope = 2.0 * bow * along / page_width;
	VERTEX.y += bow * along * along;
	NORMAL = normalize(NORMAL + vec3(-slope * NORMAL.y, 0.0, 0.0));
}

void fragment() {
	vec3 printed = texture(print_tex, print_rect.xy + UV * print_rect.zw).rgb;
	float shade = 1.0 - fold_shade * exp(-along * 12.0);
	ALBEDO = printed * tint.rgb * shade;
	ROUGHNESS = 0.9;
	SPECULAR = 0.25;
	EMISSION = printed * glow * shade;
}
"""

static var _page_shader: Shader = null

const RULES_TEXT: String = """Cíl: mít na konci kola co nejnižší součet svých karet.

Karty: 52 kusů. Každá platí číslo, které na ní je. Čísla 1 až 12 jsou čtyřikrát, 13 dvakrát a duha (0) dvakrát.

Začátek: každý dostane čtyři karty, jednou se podívá na dvě z nich a zapamatuje si je. Vrchní karta balíčku se otočí a začne odhoz. Začíná ten, kdo otevřel krabičku.

Tah, vyber jedno:
  •  Lízni z balíčku. Kartu vyměň za jednu svou (leží pak lícem dolů), nebo ji odhoď.
  •  Vezmi vrchní kartu z odhozu a vyměň ji za jednu svou. Ta pak leží lícem nahoru.
  •  Zazvoň. Ostatní odehrají ještě jeden tah a karty se otočí.

Víc za jednu: kartu z ruky můžeš dát i za dvě nebo víc svých karet. Všechny se otočí.
  •  Jsou stejné (třeba dvě sedmičky): jdou do odhozu, tvoje řada se zkrátí.
  •  Nejsou stejné: zůstanou ležet lícem nahoru a karta z ruky se přidá na konec řady (z balíčku lícem dolů, z odhozu lícem nahoru). Když nevyjde výměna tří a víc karet, dostaneš navíc trestnou kartu z balíčku, naslepo.

Síla karty platí, jen když ji lízneš a hned odhodíš:
  •  7 a 8, KUK: podívej se na jednu svou kartu, která leží lícem dolů.
  •  9 a 10, ŠPEH: podívej se na jednu cizí kartu, která leží lícem dolů.
  •  11 a 12, VÝMĚNA: vyměň naslepo jednu svou kartu za cizí.

Konec kola: když po zazvonění odehrají ostatní svůj poslední tah, nebo hned po tahu, ve kterém došel balíček.
  •  Kdo zvonil a má nejnižší součet (i společně s někým), píše si 0.
  •  Kdo zvonil a někdo má méně, píše si svůj součet a 10 navíc.
  •  Bouřka: kdo má na konci kola jen dvě 12 a dvě 13, píše si 0 a všichni ostatní 50, i ten, kdo zvonil.
Další kolo začíná ten, kdo si v tomhle zapsal nejméně; při shodě ten z nich, kdo je po směru hry první.

Konec hry: jakmile někdo překročí 100. Vyhrává ten, kdo má nejméně bodů celkem; při shodě ten, kdo měl méně v posledním kole.
Kdo má přesně 100, spadne na 50. Každému jen jednou za hru. Novou hru začíná další po směru hry od toho, kdo začínal poslední kolo."""

## The friends' ways of playing (see `CardGameAI`): careful; a risk-taker who calls with one card unseen
## and swaps for any gain; forgetful, often taking from the discard pile. Tuned so that at a table of four
## each wins about a fair share against a steady player with the default profile.
const NPC_PROFILES: Array[Dictionary] = [
	{"call_at": 5, "max_unknown": 0, "take_below": 3, "min_gain": 2.0, "forget": 0.05, "patience": 5},
	{"call_at": 7, "max_unknown": 1, "take_below": 4, "min_gain": 1.0, "forget": 0.15, "patience": 4},
	{"call_at": 6, "max_unknown": 0, "take_below": 5, "min_gain": 2.0, "forget": 0.20, "patience": 4},
]

## True on a joined player's computer: shows what the host says, decides nothing.
var mirror: bool = false
## Participant id of the local player.
var my_id: int = 1
## The participant `open_requested` and `pack_requested` speak for.
var asked_by: int = 1
var rules: CardGameRules = null
## Rules seat of the local participant, or -1 when they do not play.
var local_seat: int = -1
## 1 = NPCs think and move at their normal pace; the autotest plays faster.
## The game's sounds, made by `tools/build_sounds.py`; a name with several files plays one of them.
const SOUNDS: Dictionary = {
	&"card_slide": [preload("res://assets/sounds/card_slide_1.wav"), preload("res://assets/sounds/card_slide_2.wav"), preload("res://assets/sounds/card_slide_3.wav")],
	&"card_tap": [preload("res://assets/sounds/card_tap_1.wav"), preload("res://assets/sounds/card_tap_2.wav"), preload("res://assets/sounds/card_tap_3.wav")],
	&"card_flip": [preload("res://assets/sounds/card_flip.wav")],
	&"shuffle": [preload("res://assets/sounds/shuffle.wav")],
	&"bell": [preload("res://assets/sounds/bell.wav")],
	&"lid_open": [preload("res://assets/sounds/lid_open.wav")],
	&"lid_close": [preload("res://assets/sounds/lid_close.wav")],
}
const SOUND_PLAYERS: int = 8              # sounds that can ring at the same time
const LID_THUMP_LIFT: float = 0.005       # a lid let go from at least this high lands with a thump

var pace: float = 1.0
## NPC commands the rules refused. Must stay 0: an NPC only asks for what the rules allow.
var npc_refusals: int = 0
## The face an NPC shows between events: func(seat) -> CharacterRig.ExpressionState (the friends' moods,
## `TableTalk.resting_face`). Unset: neutral.
var resting_face: Callable = Callable()

var _center: Vector3 = Vector3.ZERO
var _local_dir: Vector3 = Vector3.BACK
var _view: Transform3D = Transform3D.IDENTITY
var _view_spread: float = 1.0            # 1 at rest, smaller when the view is zoomed in (see `_before_eyes`)
var _seats: Array[Dictionary] = []          # rules seat -> {name, dir, eye, rig, brain}
var _ready_to_play: bool = false
## The edition whose cards lie on the table.
var edition: CardEdition = null
var _cards: Array = []                      # [seat][slot] -> MeshInstance3D
var _held: MeshInstance3D = null
var _deck_stack: MeshInstance3D = null
var _deck_top: MeshInstance3D = null
var _discard_stack: MeshInstance3D = null
var _discard_top: MeshInstance3D = null
var _bell: Node3D = null
var _pad: Node3D = null
var _pad_labels: Node3D = null
var _pad_print: Node3D = null               # the pad's printed lines (shown in the box too)
var _pencil: Node3D = null
var _sheet: Node3D = null
var _sheet_base: Node3D = null              # the rules' bottom page, turning on the fold ...
var _sheet_cover: Node3D = null             # ... and the cover page
var _sheet_looks: Array[ShaderMaterial] = []   # bottom inside, bottom outside, cover outside, cover inside
var _paper: Texture2D = null
var _rules_columns: PackedStringArray = PackedStringArray()   # the text of the left and the right inner page
var _rules_font_px: int = 0                 # font size of the printed rules, in pixels of PRINT_PAGE_PX
var _read_state: int = 0                    # 0 = the rules lie on the table, 1 = taken up before the eyes, 2 = going back
var _read_open: float = 0.0                 # 0 = folded, 1 = open
var _read_light: float = 0.0                # 0 = lit as on the table, 1 = as before the eyes
var _view_fov: float = FOCUS_FOV
var _hover_line: ThingOutline = null      # outline of the target under the pointer
var _mark_line: ThingOutline = null       # outline of the marked cards and of the card selected for a swap
var _mark_hover_line: ThingOutline = null # outline of a marked or selected own card under the pointer
var _gaze: Node3D = null
var _box: PropBody = null
var _box_look: CardBox = null               # the box's look from the edition, a child of `_box`
var _in_focus: bool = false                 # the local player looks at the table (`focus_started`)
var _box_flat: Transform3D = Transform3D.IDENTITY   # where the box lies for the game (`_flat_pose`)
var _dragging: bool = false                 # the lid is being pulled
var _lid_anchor: Vector3 = Vector3.ZERO     # global place of the closed lid when the pull started
var _lid_grab: float = NAN                  # height on the lid's vertical where the pointer took hold
var _lid_off: bool = false                  # the lid is off the base (beside it or under the parked box)
var _deck_travel: float = 1.0               # 0 = the deck lies in the box, 1 = at its place on the table
var _deck_tween: Tween = null
var _packing: bool = false                  # the pieces are going back into the box (`_pack`)
var _pack_tween: Tween = null
var _park_body: Transform3D = Transform3D.IDENTITY  # where `_park_box` takes the box ...
var _park_lid: Transform3D = Transform3D.IDENTITY   # ... and its lid
var _watchers: Array[int] = []              # host: participants looking at the table now
var _box_lies: bool = false                 # the closed box was laid flat for somebody who looks at the table
var _lid_by: int = 0                        # participant pulling the lid, 0 = nobody
var _lid_goal: float = 0.0                  # how high somebody else has pulled the lid ...
var _lid_shown: float = 0.0                 # ... and how high it is shown
var _lid_told_msec: int = 0                 # when the own pull was last told to the others
var _open_wait: float = 0.0                 # mirror: seconds left to wait for the host to open the game
var _unpack_due: bool = false               # mirror: the game was taken out before it was opened here
var _host_box: Transform3D = Transform3D.IDENTITY   # mirror: where the host's box lies after packing ...
var _host_box_known: bool = false           # ... if the host said so
var _hover: Dictionary = {}
var _selected_slot: int = -1
var _marked: Array = []                     # own slots marked for `swap_many`, in the order they were marked
var _dropped: PackedInt32Array = PackedInt32Array()     # seats whose total just dropped from 100 to 50
var _npc_cooldown: float = 0.0
var _moods: Dictionary[int, float] = {}     # seat -> seconds until the face relaxes
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _sound_rng: RandomNumberGenerator = RandomNumberGenerator.new()      # its own, so sounds never change the game
var _sound_players: Array[AudioStreamPlayer3D] = []
var _next_sound_player: int = 0
## How often each sound has played (for the test).
var sounds_played: Dictionary = {}


# --------------------------------------------------------------------------------------------
# Setting up
# --------------------------------------------------------------------------------------------

## Builds the cards' material and the table pieces. `center` is the middle of the table top,
## `card_edition` the edition whose cards are played with.
func prepare(center: Vector3, card_edition: CardEdition) -> void:
	_center = center
	edition = card_edition
	_rng.randomize()
	CardArt.use(edition)
	_paper = edition.paper if edition != null and edition.paper != null else _plain_paper()
	_deck_stack = _make_pile()
	_discard_stack = _make_pile()
	_deck_top = _new_card(CardArt.BLANK)
	_discard_top = _new_card(CardArt.BLANK)
	_hover_line = ThingOutline.new(HILITE, HILITE_PX, RoomLook.EXPOSURE, -1)
	_mark_line = ThingOutline.new(SELECTED, SELECTED_PX, RoomLook.EXPOSURE)
	_mark_hover_line = ThingOutline.new(MARK_HOVER, MARK_HOVER_PX, RoomLook.EXPOSURE, -1)
	_gaze = Node3D.new()
	_gaze.name = "Gaze"
	add_child(_gaze)
	_build_bell()
	_build_pad()
	_build_pencil()
	_build_sheet()
	_build_box_look()
	_show_pieces(false)
	_ready_to_play = true


func is_prepared() -> bool:
	return _ready_to_play


func is_open() -> bool:
	return rules != null


## The closed box of the game; it must lie on the table before the game can be opened.
func set_box(box: PropBody) -> void:
	_box = box
	_build_box_look()


func box_on_table() -> bool:
	if _box == null or not is_instance_valid(_box) or _box.is_carried():
		return false
	var offset: Vector3 = _box.global_position - _center
	return Vector2(offset.x, offset.z).length() < BOX_REACH and offset.y > -0.02 and offset.y < 0.20 \
			and _box.linear_velocity.length() < 0.15


## Gives the box the look of the edition (`CardBox`) in place of the room's block, once both the box
## and the edition are known. A body without a box shape keeps the room's look.
func _build_box_look() -> void:
	if _box_look != null or _box == null or not is_instance_valid(_box) or edition == null:
		return
	var shape: CollisionShape3D = null
	for child: Node in _box.get_children():
		if child is CollisionShape3D and (child as CollisionShape3D).shape is BoxShape3D:
			shape = child
			break
	if shape == null:
		push_warning("CardTable: the card box has no box shape; it keeps the room's look.")
		return
	for child: Node in _box.get_children():
		if child is MeshInstance3D:
			_box.remove_child(child)
			child.queue_free()
	_box_look = CardBox.create(edition, (shape.shape as BoxShape3D).size)
	_box.add_child(_box_look)
	_box_look.transform = shape.transform


# --------------------------------------------------------------------------------------------
# The box: lying down, the lid, the deck in it, parking
# --------------------------------------------------------------------------------------------

## The local player starts to look at the table from the seat in direction `dir` (from the table
## centre to the seat). With no game open, the closed box lies down flat, cover up, the top edge of
## the print away from the player, so the lid can be pulled straight up.
func focus_started(dir: Vector3) -> void:
	_in_focus = true
	if rules == null:
		_local_dir = dir
	if mirror:
		net_out.emit(&"focus", [true, dir], 0)
	else:
		_watch(my_id, true, dir)


## The local player looks away from the table. With no game open, a pull on the lid ends as a
## release, the lid is put on at once and the box is free again (it stays lying flat).
func focus_ended() -> void:
	_in_focus = false
	close_rules(true)
	if _packing:
		_finish_pack()
	if rules == null:
		if _dragging:
			drag_end()
		# Somebody else's pull, and a lid that waits for the host's answer, go on.
		if _box_look != null and _lid_by == 0 and _open_wait <= 0.0:
			_stop_flight(_box_look.lid)
			_box_look.lid.transform = _box_look.lid_closed()
			_lid_off = false
	if mirror:
		net_out.emit(&"focus", [false, Vector3.ZERO], 0)
	else:
		_watch(my_id, false)


## Host and solo: `who` starts or stops looking at the table. The closed box lies down for the first
## one who looks (from the direction `dir`), and is free again when nobody looks any more.
func _watch(who: int, looks: bool, dir: Vector3 = Vector3.ZERO) -> void:
	if not looks:
		_watchers.erase(who)
		if rules == null and _watchers.is_empty():
			_free_box()
			net_out.emit(&"free", [], 0)
		return
	if not _watchers.has(who):
		_watchers.append(who)
	if rules != null or _packing or _box_look == null or not box_on_table():
		return
	if _watchers.size() > 1 and (_box_lies or _lid_by != 0):
		return
	_lay_box(_flat_pose(dir))
	net_out.emit(&"lay", [_box_flat], 0)


## The closed box lies down flat at `pose` and stays there.
func _lay_box(pose: Transform3D) -> void:
	_box.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	_box.freeze = true
	_box_flat = pose
	_box_lies = true
	_fly(_box, _box_flat, 0.3, 0.05)


## Nobody looks at the closed box any more.
func _free_box() -> void:
	_box_lies = false
	if _box != null and is_instance_valid(_box) and _box.freeze:
		if _stop_flight(_box):
			_box.global_transform = _box_flat
		_release_box()


## The table lets go of the box. A mirror's box has no physics of its own: it stays where it is until
## the host's box moves (`PropBody.follow`).
func _release_box() -> void:
	_box_lies = false
	if mirror:
		return
	_box.freeze = false
	_box.sleeping = false


## True while the table places the box itself: nobody else may move it or take it away then.
func owns_box() -> bool:
	return rules != null or _packing or _box_lies or _lid_off or _lid_by != 0 or _flying(_box)


## Press on the lid (view ray in): starts pulling it when the target under the pointer is the lid.
func drag_start(origin: Vector3, direction: Vector3) -> bool:
	if rules != null or _box_look == null or _lid_off or _dragging or _packing or _lid_by != 0 or _flying(_box):
		return false
	var target: Dictionary = _hover if bool(_hover.get("drag", false)) else pick(origin, direction)
	if not bool(target.get("drag", false)):
		return false
	_stop_flight(_box_look.lid)
	_box_look.lid.transform = _box_look.lid_closed()
	_lid_anchor = (_box_look.global_transform * _box_look.lid_closed()).origin
	_lid_grab = NAN
	_dragging = true
	_lid_by = my_id
	_set_hover({})
	if mirror:
		# The pull starts at once; the host's answer (`lid_by`) ends it when somebody was faster.
		net_out.emit(&"lid_grab", [], 0)
	else:
		net_out.emit(&"lid_by", [_lid_by], 0)
	return true


## The pointer moved while the lid is held (view ray in). The lid rises along the world's up axis
## under the pointer: it sticks over the first `LID_STICK` of the pull, then follows. Lifted to
## `LID_OFF` it comes off by itself and the game is asked to open.
func drag_to(origin: Vector3, direction: Vector3) -> void:
	if not _dragging:
		return
	# The point of the lid's vertical line through `_lid_anchor` that is closest to the ray.
	var ray: Vector3 = direction.normalized()
	var to_anchor: Vector3 = _lid_anchor - origin
	var b: float = Vector3.UP.dot(ray)
	if 1.0 - b * b < 0.01:
		return
	var height: float = (b * ray.dot(to_anchor) - Vector3.UP.dot(to_anchor)) / (1.0 - b * b)
	if is_nan(_lid_grab):
		_lid_grab = height
	var pull: float = maxf(0.0, height - _lid_grab)
	var lift: float = pull * LID_STICK_GAIN if pull <= LID_STICK else LID_STICK * LID_STICK_GAIN + (pull - LID_STICK)
	_box_look.lid.global_position = _lid_anchor + Vector3.UP * lift
	if lift < LID_OFF:
		var now: int = Time.get_ticks_msec()
		if now - _lid_told_msec >= LID_TELL_MSEC:
			_lid_told_msec = now
			net_out.emit(&"lid_lift", [lift], 0)
		return
	_lid_came_off()
	net_out.emit(&"lid_off", [], 0)
	if not mirror:
		_ask_to_open(my_id)


## The pointer let go of the lid: unless it came off, it slides back onto the box.
func drag_end() -> void:
	if not _dragging:
		return
	_dragging = false
	_lid_by = 0
	if mirror:
		net_out.emit(&"lid_free", [], 0)
	else:
		net_out.emit(&"lid_by", [0], 0)
	if not _lid_off and _box_look != null:
		_slide_lid_back()


func _slide_lid_back() -> void:
	_fly(_box_look.lid, _box_look.global_transform * _box_look.lid_closed(), 0.15, 0.0, _settle_lid.bind(lid_lift() >= LID_THUMP_LIFT))


## The lid was pulled off, by whomever: it goes beside the box. On a mirror it waits there for the host.
func _lid_came_off() -> void:
	_dragging = false
	_lid_by = 0
	_lid_off = true
	_open_wait = OPEN_WAIT_SEC if mirror else 0.0
	_sound(&"lid_open", _box_look.global_position)
	_fly(_box_look.lid, _lid_beside(), 0.35, 0.05)


## Nobody opened the game: the lid goes back on.
func _lid_goes_back() -> void:
	_lid_off = false
	_open_wait = 0.0
	_fly(_box_look.lid, _box_look.global_transform * _box_look.lid_closed(), 0.35, 0.05, _settle_lid.bind(true))


## Host and solo: `who` pulled the lid off and wants to play.
func _ask_to_open(who: int) -> void:
	asked_by = who
	open_requested.emit()
	if rules == null:
		_lid_goes_back()
		net_out.emit(&"lid_back", [who], 0)


## `who` pulls the lid now, or nobody (0). Somebody else's pull is shown by `tick`.
func _lid_held_by(who: int) -> void:
	var before: int = _lid_by
	var pulling: bool = _dragging
	_lid_by = who
	if who == my_id:
		if not _dragging:
			# The host's yes came after the player had let go again.
			_lid_by = 0
			if mirror and not _lid_off:
				net_out.emit(&"lid_free", [], 0)
		return
	_dragging = false
	if who == before or _box_look == null or _lid_off or rules != null:
		return
	if who != 0:
		_stop_flight(_box_look.lid)
		_box_look.lid.transform = _box_look.lid_closed()
		_lid_goal = 0.0
		_lid_shown = 0.0
	elif pulling or before != my_id:
		_slide_lid_back()


## Somebody else's pull on the lid, and the wait for the host's answer.
func _tick_lid(delta: float) -> void:
	if _lid_by != 0 and _lid_by != my_id and _box_look != null:
		_lid_shown = lerpf(_lid_shown, _lid_goal, 1.0 - exp(-20.0 * delta))
		_box_look.lid.global_position = (_box_look.global_transform * _box_look.lid_closed()).origin + Vector3.UP * _lid_shown
	if _open_wait > 0.0:
		_open_wait -= delta
		if _open_wait <= 0.0 and rules == null and _lid_off:
			_lid_goes_back()


func dragging() -> bool:
	return _dragging


## How high the lid is above its place on the box (for the test).
func lid_lift() -> float:
	if _box_look == null:
		return 0.0
	return (_box_look.lid.global_position - (_box_look.global_transform * _box_look.lid_closed()).origin).dot(Vector3.UP)


## The lid is back on the base; `thump`: it came down from high enough to be heard.
func _settle_lid(thump: bool = false) -> void:
	_box_look.lid.transform = _box_look.lid_closed()
	if thump:
		_sound(&"lid_close", _box_look.global_position)


## Up along the box's print (its global +Y), level with the table.
func _box_toward() -> Vector3:
	var up_print: Vector3 = _box.global_basis.y
	var level: Vector3 = Vector3(up_print.x, 0.0, up_print.z)
	return level.normalized() if level.length() > 0.001 else -_local_dir


## Lying flat, cover up, the top edge of the print away from the seat in direction `dir`.
func _flat_basis(dir: Vector3) -> Basis:
	return Basis(_right_of(dir), -dir, Vector3.UP)


## The box lying flat where it is, but not further than `BOX_FLAT_REACH` from the table centre.
func _flat_pose(dir: Vector3) -> Transform3D:
	var spot: Vector3 = _on_top(_box.global_position)
	var offset: Vector3 = spot - _center
	if offset.length() > BOX_FLAT_REACH:
		spot = _center + offset.normalized() * BOX_FLAT_REACH
	return Transform3D(_flat_basis(dir), spot + Vector3.UP * (_box_look.depth() * 0.5))


## The lid lying beside the base, cover up, on the side towards the table centre (right when the
## box lies exactly in the middle).
func _lid_beside() -> Transform3D:
	var at: Transform3D = _box_look.global_transform
	var right: Vector3 = _right_of(_local_dir)
	var side: Vector3 = right if (_center - at.origin).dot(right) >= 0.0 else -right
	return Transform3D(at.basis, at.origin + side * (_box_look.cover_half().x * 2.0 + 0.02))


## Takes the game out of the box: the open box with the game in it moves to its parking place first
## (the lid lying beside it covers the pad's place, the box may lie where the deck goes), then the
## pieces leave it one after another for their places: the rules, the pad, the pencil, the bell, the deck.
func _unpack() -> void:
	_park_box()
	_box_flight(_sheet, _sheet_home(), PARK_SEC, false)
	_box_flight(_pad, _pad_home(), PARK_SEC + UNPACK_STEP, false, func() -> void: _pad_labels.visible = true)
	_box_flight(_pencil, _pencil_home(), PARK_SEC + UNPACK_STEP * 2.0, false)
	_box_flight(_bell, _bell_rest(), PARK_SEC + UNPACK_STEP * 3.0, false)
	_deck_tween = create_tween()
	_deck_tween.tween_interval((PARK_SEC + UNPACK_STEP * 4.0) / pace)
	_deck_tween.tween_method(_step_deck, 0.0, 1.0, DECK_LIFT_SEC / pace)
	_deck_tween.tween_callback(func() -> void:
		_deck_travel = 1.0
		_refresh_piles())


## The game lies in the open box and nobody takes it out yet.
func _can_unpack() -> bool:
	return rules != null and _box_look != null and _deck_travel < 1.0 and not _deck_lifting()


func _step_deck(amount: float) -> void:
	_deck_travel = minf(amount, 0.999)
	_refresh_piles()


## True while the game comes out of the box (`_unpack`).
func _deck_lifting() -> bool:
	return _deck_tween != null and _deck_tween.is_running()


## True while the game goes back into the box (`_pack`) and the lid goes on.
func packing() -> bool:
	return _packing


## The pieces in the open box: the deck, the bell and the pencil in the insert, the pad on top of it
## and the folded rules on the pad. The pad stays blank until it lies on the table.
func _place_in_box() -> void:
	var box: Transform3D = _box_look.global_transform
	_bell.global_transform = box * _box_look.spot(&"bell")
	_pencil.global_transform = _pencil_in_box()
	_pad.global_transform = _pad_in_box()
	_sheet.global_transform = _sheet_in_box()
	_pad_labels.visible = false


func _pencil_in_box() -> Transform3D:
	return _box_look.global_transform * _box_look.spot(&"pencil") * Transform3D(Basis.IDENTITY, Vector3(0.0, PENCIL_RADIUS, 0.0))


func _pad_in_box() -> Transform3D:
	return _box_look.global_transform * _box_look.spot(&"top") * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.004))


## On the pad, a little askew (over the pad's binding strip, which stands 1 mm above the paper).
func _sheet_in_box() -> Transform3D:
	return _box_look.global_transform * _box_look.spot(&"top") \
			* Transform3D(Basis(Vector3.UP, 0.05), Vector3(0.004, PAD_THICKNESS + 0.001, -0.004))


## The pieces at their places on the table, the pad written on.
func _place_at_home() -> void:
	_bell.global_transform = _bell_rest()
	_pad.global_transform = _pad_home()
	_pencil.global_transform = _pencil_home()
	_sheet.global_transform = _sheet_home()
	_pad_labels.visible = true


## Puts the game back into the parked box, one piece after another (the deck, the bell, the pencil,
## the pad and the rules); then the lid goes on. `deck_from` is the bottom middle of the deck on the table.
func _pack(deck_from: Vector3) -> void:
	_packing = true
	_box.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	_box.freeze = true
	var box: Transform3D = _box_look.global_transform
	var shift: Vector3 = (box * _box_look.spot(&"deck")).origin - deck_from
	_box_flight(_deck_stack, _deck_stack.global_transform.translated(shift), 0.0, true)
	_box_flight(_deck_top, _deck_top.global_transform.translated(shift), 0.0, true)
	_box_flight(_bell, box * _box_look.spot(&"bell"), UNPACK_STEP, true)
	_box_flight(_pencil, _pencil_in_box(), UNPACK_STEP * 2.0, true)
	_pad_labels.visible = false
	_box_flight(_pad, _pad_in_box(), UNPACK_STEP * 3.0, true)
	_box_flight(_sheet, _sheet_in_box(), UNPACK_STEP * 4.0, true)
	_pack_tween = create_tween()
	_pack_tween.tween_interval((UNPACK_STEP * 4.0 + PIECE_SEC) / pace)
	_pack_tween.tween_callback(_close_lid)


## The lid goes onto the base; once it is on, the pieces are out of sight and the box is free.
func _close_lid() -> void:
	_packing = true
	_lid_off = false
	var lid: Node3D = _box_look.lid
	_fly(lid, _box_look.global_transform * _box_look.lid_closed(), 0.35, 0.06, _lid_on_after_pack)


## Packing: the lid has come down onto the base.
func _lid_on_after_pack() -> void:
	_sound(&"lid_close", _box_look.global_position)
	_finish_pack()


## Ends the packing at once: the pieces in the box out of sight, the lid on, the box free.
func _finish_pack() -> void:
	_packing = false
	if _pack_tween != null and _pack_tween.is_valid():
		_pack_tween.kill()
	_pack_tween = null
	for piece: Node3D in [_deck_stack, _deck_top, _discard_stack, _discard_top, _bell, _pad, _pencil, _sheet]:
		_stop_flight(piece)
	_show_pieces(false)
	if _box_look != null:
		_stop_flight(_box_look.lid)
		_box_look.lid.transform = _box_look.lid_closed()
		_lid_off = false
	if _box != null and is_instance_valid(_box):
		_release_box()
		_go_to_host_box()


## Mirror: each table parks the box for its own player, so after packing the closed box goes to where
## the host's lies.
func _go_to_host_box() -> void:
	if not _host_box_known or _box == null or not is_instance_valid(_box):
		return
	_host_box_known = false
	_fly(_box, _host_box, 0.35, 0.04)


## Moves a piece between the open box and the table after `delay` seconds: out of the box (to `to`)
## it first rises straight up by `BOX_LIFT` and only then moves aside; into the box (`into`, to `to`
## in the box) it comes from above and sinks straight in.
func _box_flight(node: Node3D, to: Transform3D, delay: float, into: bool, then: Callable = Callable()) -> void:
	_stop_flight(node)
	var tween: Tween = node.create_tween()
	node.set_meta(&"tween", tween)
	if delay > 0.0:
		tween.tween_interval(delay / pace)
	var start: Array[Transform3D] = [node.global_transform]      # lambdas copy plain locals
	tween.tween_callback(func() -> void: start[0] = node.global_transform)
	tween.tween_method(func(amount: float) -> void:
		node.global_transform = _box_between(to, start[0], 1.0 - amount) if into else _box_between(start[0], to, amount),
			0.0, 1.0, PIECE_SEC / pace)
	if then.is_valid():
		tween.tween_callback(then)


## The place `amount` (0..1) of the way from `in_box` to `outside` (see `_box_path`).
static func _box_between(in_box: Transform3D, outside: Transform3D, amount: float) -> Transform3D:
	var aside: float = smoothstep(0.2, 0.8, amount)
	var turn: Quaternion = in_box.basis.orthonormalized().get_rotation_quaternion().slerp(outside.basis.orthonormalized().get_rotation_quaternion(), aside)
	var scale_now: Vector3 = in_box.basis.get_scale().lerp(outside.basis.get_scale(), aside)
	return Transform3D(Basis(turn).scaled_local(scale_now), _box_path(in_box.origin, outside.origin, amount, BOX_LIFT))


## A point `amount` (0..1) of the way from a place in the box to one outside: over the first quarter
## it rises straight up by `lift`, it moves aside at that height (over the lid lying beside the box)
## and over the last quarter it comes straight down to the place outside.
static func _box_path(in_box: Vector3, outside: Vector3, amount: float, lift: float) -> Vector3:
	var aside: float = smoothstep(0.2, 0.8, amount)
	var rise: float = smoothstep(0.0, 0.25, amount) * (1.0 - smoothstep(0.75, 1.0, amount))
	return in_box.lerp(outside, aside) + Vector3.UP * (lift * rise)


## The open box waits at `BOX_PARK` while the game is on: the lid upside down on the table, the base
## sitting in it. The lid flies 0.1 s ahead of the base.
func _park_box() -> void:
	if _box == null or not is_instance_valid(_box):
		return
	_box.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	_box.freeze = true
	var spot: Vector3 = _spot(BOX_PARK.x, BOX_PARK.y)
	if _box_look == null:
		# The room's old block (no box shape): parked upright, as before phase E.
		_fly(_box, Transform3D(Basis(Vector3.UP, atan2(_local_dir.x, _local_dir.z) + 0.5), spot + Vector3.UP * _box.rest_offset), 0.5, 0.08)
		return
	var depth: float = _box_look.depth()
	# Straight, as the pieces lie: a turned box would reach over the table's edge (play test v03).
	var turn: Basis = _flat_basis(_local_dir)
	var body_to: Transform3D = Transform3D(turn, spot + Vector3.UP * (depth * 0.5 + CardBox.WALL))
	var lid: Node3D = _box_look.lid
	var lid_to: Transform3D = Transform3D(turn * Basis(Vector3.UP, PI), spot + Vector3.UP * (depth * 0.5))
	_park_body = body_to
	_park_lid = lid_to
	_stop_flight(_box)
	_stop_flight(lid)
	# One tween for both: the lid is a child of the box, so it is placed after the box in every step.
	var tween: Tween = create_tween()
	tween.tween_method(_step_park.bind(_box.global_transform, body_to, lid.global_transform, lid_to), 0.0, 0.6, PARK_SEC / pace)
	_box.set_meta(&"tween", tween)
	lid.set_meta(&"tween", tween)


func _step_park(time: float, body_from: Transform3D, body_to: Transform3D, lid_from: Transform3D, lid_to: Transform3D) -> void:
	_box.global_transform = _between(body_from, body_to, clampf((time - 0.1) / 0.5, 0.0, 1.0), 0.08)
	_box_look.lid.global_transform = _between(lid_from, lid_to, clampf(time / 0.5, 0.0, 1.0), 0.08)
	if rules != null and _deck_travel < 1.0:
		# The game still lies in the box and goes along.
		_place_in_box()
		_refresh_piles()


## True while `_fly` (or the parking) moves `node`.
func _flying(node: Node3D) -> bool:
	if node == null or not node.has_meta(&"tween"):
		return false
	var running: Tween = node.get_meta(&"tween")
	return running != null and running.is_valid() and running.is_running()


## Stops a running flight of `node` where it is. Returns whether one was running.
func _stop_flight(node: Node3D) -> bool:
	var was: bool = _flying(node)
	if node != null and node.has_meta(&"tween"):
		var running: Tween = node.get_meta(&"tween")
		if running != null and running.is_valid():
			running.kill()
	return was


## Where a seat looks from when it concentrates on the table (the focus view of the local player),
## at rest. `dir` points from the table centre to the seat.
static func focus_view(center: Vector3, dir: Vector3) -> Transform3D:
	var eye: Vector3 = center + dir * 0.88 + Vector3.UP * 0.74
	return Transform3D(Basis.IDENTITY, eye).looking_at(center - dir * 0.06, Vector3.UP)


## Field of view when zoomed in by `amount` (0 = at rest, 1 = fully). Each step magnifies by the same factor.
static func zoom_fov(amount: float) -> float:
	var rest: float = tan(deg_to_rad(FOCUS_FOV) * 0.5)
	var full: float = tan(deg_to_rad(ZOOM_FOV) * 0.5)
	return rad_to_deg(atan(rest * pow(full / rest, clampf(amount, 0.0, 1.0))) * 2.0)


## The focus view zoomed in by `amount`, aimed by `aim`: x = turned to the left and y = turned up
## from the view at rest (radians), z = how far the eye leans over the table (0..1).
static func zoom_view(center: Vector3, dir: Vector3, amount: float, aim: Vector3) -> Transform3D:
	var rest: Vector2 = _angles(-focus_view(center, dir).basis.z)
	var forward: Vector3 = Basis.from_euler(Vector3(rest.y + aim.y, rest.x + aim.x, 0.0)) * Vector3.FORWARD
	return Transform3D(_zoom_basis(dir, forward), _zoom_eye(center, dir, amount, aim.z))


## The aim for `zoom_view()` when the wheel is turned with the pointer at the screen place `screen`
## (x to the right, y up, both -1..1) over the world point `point`. The point stays near the pointer
## while it grows, and moves towards the middle of the screen (`ZOOM_CENTER`), so a face or a row at
## the edge of the view at rest is not cut off. `aspect` = width of the view divided by its height.
static func zoom_aim(center: Vector3, dir: Vector3, amount: float, point: Vector3, screen: Vector2, aspect: float) -> Vector3:
	# Cards on the far side are seen at a flat angle: the further away the point, the more the eye leans in.
	var lean: float = clampf(0.5 - (point - center).dot(dir) / ROW_RADIUS * 0.5, 0.0, 1.0)
	var half: float = tan(deg_to_rad(zoom_fov(amount)) * 0.5)
	# The pointer's ray as the camera sees it, and the direction it has to have in the room.
	var place: Vector2 = screen * (1.0 - ZOOM_CENTER * amount)
	var ray: Vector3 = Vector3(place.x * aspect * half, place.y * half, -1.0).normalized()
	var wanted: Vector3 = (point - _zoom_eye(center, dir, amount, lean)).normalized()
	# Turn the view until its pointer ray is the wanted direction. A few rounds are enough.
	var forward: Vector3 = wanted
	for _pass: int in range(8):
		forward = (Quaternion(_zoom_basis(dir, forward) * ray, wanted) * forward).normalized()
	var rest: Vector2 = _angles(-focus_view(center, dir).basis.z)
	var angles: Vector2 = _angles(forward)
	return Vector3(wrapf(angles.x - rest.x, -PI, PI), clampf(angles.y, deg_to_rad(-88.0), deg_to_rad(30.0)) - rest.y, lean)


## What the pointer's ray points at, for the zoom: the place on the table, or a place at about the
## friends' distance when the ray misses the table.
static func zoom_point(center: Vector3, origin: Vector3, normal: Vector3) -> Vector3:
	var hit: Variant = Plane(Vector3.UP, center.y).intersects_ray(origin, normal)
	if hit != null:
		var spot: Vector3 = hit
		if Vector2(spot.x - center.x, spot.z - center.z).length() < ZOOM_REACH:
			return spot
	return origin + normal * ZOOM_FAR


static func _zoom_eye(center: Vector3, dir: Vector3, amount: float, lean: float) -> Vector3:
	return center + dir * (0.88 - ZOOM_LEAN_IN * amount * lean) + Vector3.UP * (0.74 + ZOOM_LEAN_UP * amount * lean)


## A view that looks along `forward`. Looking down on the table, its far side stays at the top of
## the picture (the table does not turn on the screen); looking level, the view stays upright.
static func _zoom_basis(dir: Vector3, forward: Vector3) -> Basis:
	return Basis.looking_at(forward, Vector3.UP.lerp(-dir, smoothstep(0.5, 0.95, -forward.y)))


## A direction as angles: x = turned to the left of -Z, y = raised above level (radians).
static func _angles(forward: Vector3) -> Vector2:
	return Vector2(atan2(-forward.x, -forward.z), asin(clampf(forward.y, -1.0, 1.0)))


## The place of the card a seated character holds: in front of its right shoulder, above the table
## (`center`, the middle of the table top), its face to the holder. `dir` points from the table
## centre to the seat. The card of the local seat faces the table view, not the head of the body.
static func hold_place(hold: CharacterCardHold, center: Vector3, dir: Vector3, local: bool) -> Transform3D:
	var offset: Vector3 = HOLD_LOCAL if local else HOLD_FRIEND
	var pos: Vector3 = hold.shoulder_world() - dir * offset.z + Vector3.UP.cross(dir) * offset.x
	pos.y = center.y + offset.y
	if not local:
		return _facing(pos, hold.eye_world())
	# Seen from above, a card that stands upright in the room leans far over in the picture.
	var view: Transform3D = focus_view(center, dir)
	return _facing(pos, view.origin, view.basis.y.lerp(Vector3.UP, HOLD_LEAN))


## Tells the table where the local player looks from right now and with which field of view (the
## view may be zoomed in). What is lifted up in front of the eyes stays in front of them.
func set_view(view: Transform3D, fov: float = FOCUS_FOV) -> void:
	_view = view
	_view_spread = sqrt(tan(deg_to_rad(fov) * 0.5) / tan(deg_to_rad(FOCUS_FOV) * 0.5))
	_view_fov = fov
	if _read_state == 1 and _read_light >= 1.0:
		_sheet.global_transform = _read_pose()
	# A card in the hand stays in the hand; only a local seat without a body holds it before the eyes.
	if _held == null or rules == null or local_seat < 0 or rules.current_seat != local_seat or _hand(local_seat) != null:
		return
	var running: Tween = _held.get_meta(&"tween") if _held.has_meta(&"tween") else null
	if running == null or not running.is_running():
		_held.global_transform = _hold_xform(local_seat)


## Lays the game out. `seats` in playing order: {name, dir (from the table centre to the seat),
## eye (world), rig, npc}. `local` is the index of the local participant in `seats`, or -1.
## In a network game the seats are the same on every computer, with `participant` and `npc` = false.
func open(new_rules: CardGameRules, seats: Array[Dictionary], local: int) -> void:
	close_rules(true)
	if _packing:
		_finish_pack()
	rules = new_rules
	local_seat = local
	_dragging = false
	_lid_by = 0
	_open_wait = 0.0
	_box_lies = false
	_host_box_known = false
	_seats = seats
	_local_dir = (seats[maxi(local, 0)]["dir"] as Vector3)
	_view = focus_view(_center, _local_dir)
	_view_spread = 1.0
	_cards.clear()
	for index: int in range(seats.size()):
		var row: Array = []
		row.resize(rules.cards_per_seat())
		_cards.append(row)
		var seat: Dictionary = seats[index]
		seat["brain"] = null
		if bool(seat.get("npc", false)):
			# A friend plays their own way (`"profile"`, from their sheet); a seat without one by its place.
			seat["brain"] = CardGameAI.new(index, seats.size(), _rng.randi(), NPC_PROFILES[posmod(int(seat.get("profile", index)), NPC_PROFILES.size())], rules.config)
		var rig: CharacterRig = seat["rig"]
		if rig != null and _shows_face(index):
			rig.set_eye_target(_gaze)
	rules.happened.connect(_on_event)
	rules.secret.connect(_on_secret)
	_selected_slot = -1
	_gaze.global_position = _center
	var has_box: bool = _box != null and is_instance_valid(_box)
	if has_box and _box_look != null and not _lid_off:
		# Opened without the lid drag: the box lies down and the lid lies beside it at once.
		_box.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		_box.freeze = true
		_stop_flight(_box)
		_box_flat = _flat_pose(_local_dir)
		_box.global_transform = _box_flat
		_stop_flight(_box_look.lid)
		_box_look.lid.global_transform = _lid_beside()
		_lid_off = true
	# The whole game starts in the box and comes out piece by piece (`activate`, act "lift").
	_deck_travel = 0.0 if has_box and _box_look != null else 1.0
	_show_pieces(true)
	if _deck_travel < 1.0:
		_place_in_box()
	else:
		_place_at_home()
	_update_pad()
	_refresh_piles()
	if has_box and _deck_travel >= 1.0:
		_park_box()
	if _unpack_due:
		_unpack_due = false
		if _can_unpack():
			_unpack()


## Puts everything back into the box: piece by piece when the game was out on the table.
func close() -> void:
	if rules == null:
		return
	close_rules(true)
	var unpacked: bool = _deck_travel >= 1.0 and not _deck_lifting()
	var deck_from: Vector3 = _pile_pos(true)
	rules.happened.disconnect(_on_event)
	rules.secret.disconnect(_on_secret)
	for index: int in range(_seats.size()):
		var hold: CharacterCardHold = _hand(index)
		if hold != null:
			hold.drop()
	for index: int in range(_seats.size()):
		var rig: CharacterRig = _seats[index]["rig"]
		if rig != null and _shows_face(index):
			rig.set_expression(CharacterRig.ExpressionState.NEUTRAL)
			if not bool(_seats[index].get("npc", false)):
				rig.set_eye_target(null)
	rules = null
	_seats = []
	_moods.clear()
	_clear_cards()
	_hover = {}
	_hover_line.clear()
	_clear_marks()
	if _deck_tween != null and _deck_tween.is_valid():
		_deck_tween.kill()
	_deck_tween = null
	_deck_travel = 1.0
	for piece: Node3D in [_deck_stack, _deck_top, _discard_stack, _discard_top, _bell, _pad, _pencil, _sheet]:
		_stop_flight(piece)
	_discard_stack.visible = false
	_discard_top.visible = false
	if _box == null or not is_instance_valid(_box) or _box_look == null:
		_show_pieces(false)
		if _box != null and is_instance_valid(_box):
			_stop_flight(_box)
			_release_box()
			if not mirror:
				net_out.emit(&"close", [_box.global_transform], 0)
			_go_to_host_box()
		return
	if _stop_flight(_box):
		# Still on its way to the parking place: there at once.
		_box.global_transform = _park_body
		_box_look.lid.global_transform = _park_lid
	if not mirror:
		# Closed, the box lies on the table itself, no longer in the upturned lid.
		net_out.emit(&"close", [Transform3D(_box.global_basis, _on_top(_box.global_position) + Vector3.UP * (_box_look.depth() * 0.5))], 0)
	if unpacked:
		_pack(deck_from)
	else:
		# Closed before the game came out: the pieces are in the box already; the closed box stays lying flat.
		_show_pieces(false)
		_close_lid()


# --------------------------------------------------------------------------------------------
# Network game: the other tables
# --------------------------------------------------------------------------------------------

## What came from another table: on the host the wish of participant `from`, on a mirror the host's word.
func net_in(what: StringName, args: Array, from: int) -> void:
	if mirror:
		_host_says(what, args)
	else:
		_player_wants(what, args, from)


func _player_wants(what: StringName, args: Array, from: int) -> void:
	match what:
		&"focus":                 # [looks at the table, direction of the seat]
			_watch(from, bool(args[0]), args[1])
		&"lid_grab":
			if rules == null and _box_look != null and _lid_by == 0 and not _lid_off and not _packing \
					and box_on_table() and not _flying(_box):
				_lid_held_by(from)
			net_out.emit(&"lid_by", [_lid_by], 0)
		&"lid_lift":              # [height in metres]
			if _lid_by == from:
				_lid_goal = clampf(float(args[0]), 0.0, LID_OFF)
				net_out.emit(&"lid_lift", [_lid_goal], from)
		&"lid_free":
			if _lid_by == from:
				_lid_held_by(0)
			net_out.emit(&"lid_by", [_lid_by], 0)
		&"lid_off":
			if rules != null:
				return
			if _lid_by != from:
				net_out.emit(&"lid_back", [from], 0)
				return
			_lid_came_off()
			net_out.emit(&"lid_off", [], from)
			_ask_to_open(from)
		&"open":                  # a box without the look of an edition has no lid to pull
			if rules == null and box_on_table():
				asked_by = from
				open_requested.emit()
		&"unpack":
			if _can_unpack():
				_unpack()
				net_out.emit(&"unpack", [], 0)
		&"pack":
			if rules != null and rules.phase == CardGameRules.Phase.BOXED and _deck_travel >= 1.0:
				asked_by = from
				pack_requested.emit()


func _host_says(what: StringName, args: Array) -> void:
	match what:
		&"lay":                   # [pose of the box]
			if rules == null and _box_look != null:
				if _packing:
					_finish_pack()
				_lay_box(args[0])
		&"free":
			_free_box()
		&"lid_by":                # [participant, 0 = nobody]
			_lid_held_by(int(args[0]))
		&"lid_lift":              # [height in metres]
			_lid_goal = float(args[0])
		&"lid_off":
			if rules == null and _box_look != null and not _lid_off:
				_lid_came_off()
		&"lid_back":              # [participant who wanted to open the game]
			if rules == null and _box_look != null and _lid_off:
				_lid_goes_back()
			if int(args[0]) == my_id:
				open_refused.emit()
		&"unpack":
			if rules == null:
				_unpack_due = true
			elif _can_unpack():
				_unpack()
		&"close":                 # [pose of the host's box]
			_unpack_due = false
			_host_box = args[0]
			_host_box_known = true
			close()
			if not _packing:
				_go_to_host_box()


## A player left the network game. To be called on every computer before their body goes away. On the
## host the lid they held is free again, and their seat plays on by itself, so the game does not stop.
func participant_left(who: int) -> void:
	if not mirror:
		if _lid_by == who:
			_lid_held_by(0)
			net_out.emit(&"lid_by", [0], 0)
		_watch(who, false)
	if rules == null:
		return
	for seat: int in range(_seats.size()):
		if int(_seats[seat].get("participant", 0)) != who or seat == local_seat:
			continue
		var hold: CharacterCardHold = _hand(seat)
		var card: MeshInstance3D = hold.card as MeshInstance3D if hold != null else null
		_seats[seat]["rig"] = null
		if card != null:
			_stop_flight(card)
			hold.card = null
			var slot: int = (_cards[seat] as Array).find(card)
			if card == _held:
				_fly(card, _hold_xform(seat), MOVE_SEC, 0.05)
			elif slot != -1:
				_fly(card, _row_xform(seat, slot), MOVE_SEC, 0.03)
			else:
				_landed_on_discard(card)
		if not mirror:
			_play_for(seat)


## Host: a brain plays on for a seat whose player left. It knows what lies face up and what the seat
## looked at.
func _play_for(seat: int) -> void:
	var brain: CardGameAI = CardGameAI.new(seat, _seats.size(), _rng.randi(), NPC_PROFILES[seat % NPC_PROFILES.size()], rules.config)
	var view: Dictionary = rules.view_for(seat)
	brain.next_command(view)          # it takes in the rows as they lie; what it would do does not matter yet
	for slot: int in range(rules.row_size(seat)):
		if rules.has_peeked(seat, slot):
			brain.learn({"type": "peek", "owner": seat, "slot": slot, "card": rules._slots[seat][slot]})
	if int(view["held"]) != CardDeck.NO_CARD and rules.current_seat == seat:
		brain.learn({"type": "draw", "card": view["held"]})
	_seats[seat]["brain"] = brain
	_busy(1.0)


# --------------------------------------------------------------------------------------------
# What the local seat can touch
# --------------------------------------------------------------------------------------------

## Things the local seat may use right now. Each: {kind, pos, toward, half, text} and either
## `cmd` (a command for the rules) or `act` (something the table or the game does).
func targets() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _ready_to_play:
		return out
	if _packing or _read_state != 0:
		return out
	if rules == null:
		if not box_on_table():
			return out
		if _box_look == null:
			out.append({"kind": "box", "pos": _on_top(_box.global_position), "toward": -_local_dir, "half": Vector2(0.10, 0.10),
					"text": "Otevřít krabičku", "act": "open"})
		elif _in_focus and not _lid_off and (_lid_by == 0 or _lid_by == my_id):
			# The middle of the cover, on top of the lid: the pointer takes hold where the cover is seen.
			out.append({"kind": "box", "pos": _box_look.global_transform * Vector3(0.0, 0.0, _box_look.depth() * 0.5),
					"toward": _box_toward(), "half": _box_look.cover_half(), "text": "Sundat víko (táhni nahoru)",
					"act": "lid", "drag": true})
		return out
	if _deck_travel < 1.0:
		# The game still lies in its box: taking it out is the only thing to do.
		if local_seat >= 0 and not _deck_lifting() and _box_look != null:
			out.append({"kind": "box", "pos": _box_look.global_transform * Vector3(0.0, 0.0, _box_look.depth() * 0.5 - CardBox.WALL),
					"toward": _box_toward(), "half": _box_look.cover_half(), "text": "Vyndat hru", "act": "lift"})
		return out
	out.append({"kind": "sheet", "pos": _on_top(_sheet.global_position), "toward": -_local_dir,
			"half": SHEET_SIZE * 0.5 + Vector2(0.0035, 0.004),
			"text": "Přečíst pravidla", "act": "sheet"})
	if local_seat < 0:
		return out
	var me: int = local_seat
	match rules.phase:
		CardGameRules.Phase.BOXED:
			out.append(_pile_target("deck", "Zamíchat", {"cmd": "shuffle"}))
			if _box != null and is_instance_valid(_box):
				var depth: float = _box_look.depth() if _box_look != null else 0.0
				out.append({"kind": "box", "pos": _on_top(_box.global_position) + Vector3.UP * depth, "toward": _box_toward(),
						"half": _box_look.cover_half() if _box_look != null else Vector2(0.09, 0.09),
						"text": "Sklidit hru", "act": "pack"})
		CardGameRules.Phase.DEAL:
			var deal: Dictionary = _pile_target("deck", "Rozdat kartu", {"cmd": "deal"})
			deal["repeat"] = true
			out.append(deal)
		CardGameRules.Phase.PEEK:
			if rules.peeks_left(me) > 0:
				for slot: int in range(rules.row_size(me)):
					if not rules.has_peeked(me, slot):
						out.append(_slot_target(me, slot, "Podívat se", {"cmd": "peek", "slot": slot}))
		CardGameRules.Phase.PLAY:
			if rules.current_seat == me:
				_add_turn_targets(out, me)
		CardGameRules.Phase.REVEAL:
			for slot: int in range(rules.row_size(me)):
				if not rules.is_revealed(me, slot):
					out.append(_slot_target(me, slot, "Otočit", {"cmd": "reveal", "slot": slot}))
		CardGameRules.Phase.SCORE:
			out.append({"kind": "pad", "pos": _on_top(_pad.global_position), "toward": -_local_dir, "half": PAD_SIZE * 0.5,
					"text": "Zapsat skóre", "cmd": {"cmd": "write_score"}})
		CardGameRules.Phase.ROUND_DONE, CardGameRules.Phase.GAME_OVER:
			out.append(_pile_target("deck", "Sebrat karty", {"cmd": "collect"}))
	return out


func _add_turn_targets(out: Array[Dictionary], me: int) -> void:
	match rules.step:
		CardGameRules.Step.CHOOSE:
			out.append(_pile_target("deck", "Líznout", {"cmd": "draw"}))
			if rules.discard_count() > 0:
				out.append(_pile_target("discard", "Vzít z odhozu", {"cmd": "take_discard"}))
			if rules.caller == -1:
				out.append({"kind": "bell", "pos": _on_top(_bell.global_position), "toward": -_local_dir, "half": Vector2(0.045, 0.045),
						"text": "Zazvonit: konec kola", "cmd": {"cmd": "call"}})
		CardGameRules.Step.HOLD_DECK, CardGameRules.Step.HOLD_DISCARD:
			# Left click swaps one card; right click marks cards for `swap_many`, which a left click on
			# any marked card confirms once two or more are marked. Once a card is marked, a left click on
			# an unmarked card marks it too: a single swap there ended the turn with the set half picked
			# (play test with Eda, F10c). The one marked card alone can still be swapped, and says so.
			for slot: int in range(rules.row_size(me)):
				var marked: bool = _marked.has(slot)
				var target: Dictionary
				if marked and _marked.size() >= 2:
					# The clicked card is named first, so the held card takes its place (the rules put it
					# in the first named slot); the other marked cards follow in the order they were marked.
					var named: Array = _marked.duplicate()
					named.erase(slot)
					named.push_front(slot)
					target = _slot_target(me, slot, "Vyměnit označené karty", {"cmd": "swap_many", "slots": named})
				elif marked:
					target = _slot_target(me, slot, "Vyměnit jen tuhle kartu", {"cmd": "swap", "slot": slot})
				elif not _marked.is_empty():
					target = _slot_target(me, slot, "Označit i tuhle kartu", {})
					target.erase("cmd")
					target["act"] = "mark"
				else:
					target = _slot_target(me, slot, "Vyměnit za tuhle kartu", {"cmd": "swap", "slot": slot})
				target["alt"] = "mark"
				target["alt_text"] = "Odznačit" if marked else "Označit"
				out.append(target)
			if rules.step == CardGameRules.Step.HOLD_DECK:
				out.append(_pile_target("discard", "Odhodit" if _held_power() == CardDeck.Power.NONE else "Odhodit a použít sílu",
						{"cmd": "discard"}))
		CardGameRules.Step.POWER:
			match rules.pending_power:
				CardDeck.Power.PEEK_OWN:
					for slot: int in range(rules.row_size(me)):
						if not rules.is_revealed(me, slot):
							out.append(_slot_target(me, slot, "Podívat se", {"cmd": "power_peek", "target": me, "slot": slot}))
				CardDeck.Power.PEEK_OTHER:
					for other: int in range(_seats.size()):
						if other != me:
							for slot: int in range(rules.row_size(other)):
								if not rules.is_revealed(other, slot):
									out.append(_slot_target(other, slot, "Podívat se", {"cmd": "power_peek", "target": other, "slot": slot}))
				CardDeck.Power.SWAP:
					for slot: int in range(rules.row_size(me)):
						var choice: Dictionary = _slot_target(me, slot, "Vybrat svou kartu", {})
						choice.erase("cmd")
						choice["act"] = "select"
						out.append(choice)
					if _selected_slot != -1:
						for other: int in range(_seats.size()):
							if other != me:
								for slot: int in range(rules.row_size(other)):
									out.append(_slot_target(other, slot, "Vyměnit za tuhle kartu",
											{"cmd": "power_swap", "slot": _selected_slot, "target": other, "target_slot": slot}))


func _slot_target(seat: int, slot: int, text: String, command: Dictionary) -> Dictionary:
	var lift: Vector3 = Vector3.UP * _mark_lift(seat, slot)
	return {"kind": "slot", "seat": seat, "slot": slot, "pos": _slot_pos(seat, slot) + lift, "aim": slot_aim(seat, slot) + lift,
			"toward": -(_seats[seat]["dir"] as Vector3),
			"half": CardArt.CARD_SIZE * 0.5 + Vector2(0.004, 0.004), "text": text, "cmd": command}


func _pile_target(kind: String, text: String, command: Dictionary) -> Dictionary:
	return {"kind": kind, "pos": _pile_pos(kind == "deck"), "toward": -_local_dir,
			"half": CardArt.CARD_SIZE * 0.5 + Vector2(0.006, 0.006), "text": text, "cmd": command}


## The target under a view ray, or {}. Each target is hit in the level plane at its own height
## (the table for most, the cover for the closed box). A hit on a row card finds that card; where cards
## overlap, the one lying on top is found (the later card of a squeezed row, `OVERLAP_LIFT`, and a
## marked card, `MARK_LIFT`).
## Otherwise the target with the nearest middle (targets reach a little past their thing).
func pick(origin: Vector3, direction: Vector3) -> Dictionary:
	if absf(direction.y) < 0.0001:
		return {}
	var best: Dictionary = {}
	var best_on_card: bool = false
	var best_score: float = -INF
	for target: Dictionary in targets():
		var pos: Vector3 = target["pos"]
		var distance: float = (pos.y - origin.y) / direction.y
		if distance <= 0.0:
			continue
		var hit: Vector3 = origin + direction * distance
		var toward: Vector3 = target["toward"]
		var offset: Vector3 = hit - pos
		var half: Vector2 = target["half"]
		var along: float = offset.dot(toward)
		var across: float = offset.dot(Vector3.UP.cross(toward))
		if absf(across) > half.x or absf(along) > half.y:
			continue
		var on_card: bool = String(target["kind"]) == "slot" and absf(across) <= CardArt.CARD_SIZE.x * 0.5 \
				and absf(along) <= CardArt.CARD_SIZE.y * 0.5
		var score: float = pos.y if on_card else -offset.length()
		if (on_card and not best_on_card) or (on_card == best_on_card and score > best_score):
			best = target
			best_on_card = on_card
			best_score = score
	return best


## Point the view at the table: remembers what is under the ray and frames it.
func hover_ray(origin: Vector3, direction: Vector3) -> void:
	_set_hover(pick(origin, direction))


func clear_hover() -> void:
	_set_hover({})


func _set_hover(target: Dictionary) -> void:
	_hover = target
	var nodes: Array[Node3D] = nodes_of(target)
	var none: Array[Node3D] = []
	var on_mark: bool = String(target.get("kind", "")) == "slot" and _is_marked(int(target["seat"]), int(target["slot"]))
	_hover_line.show_on(none if on_mark else nodes)
	_mark_hover_line.show_on(nodes if on_mark else none)


## The nodes a target stands for (what its outline goes around); none for an empty target.
func nodes_of(target: Dictionary) -> Array[Node3D]:
	var out: Array[Node3D] = []
	match String(target.get("kind", "")):
		"slot":
			var seat: int = int(target["seat"])
			var slot: int = int(target["slot"])
			if seat < _cards.size() and slot < (_cards[seat] as Array).size() and _cards[seat][slot] != null:
				out.append(_cards[seat][slot])
		"deck":
			out.append_array([_deck_stack, _deck_top])
		"discard":
			out.append_array([_discard_stack, _discard_top])
		"box":
			if _box_look != null:
				out.append(_box_look)
				if rules != null and _deck_travel < 1.0 and not _deck_lifting():
					# The open box with the game in it: one thing.
					out.append_array([_sheet, _pad, _pencil, _bell, _deck_stack, _deck_top])
			elif _box != null and is_instance_valid(_box):
				out.append(_box)
		"pad":
			out.append(_pad)
		"sheet":
			out.append(_sheet)
		"bell":
			out.append(_bell)
	return out


## What the outline under the pointer goes around now (for tests).
func hover_outlined() -> Array[Node3D]:
	var shown: Array[Node3D] = _hover_line.shown_nodes()
	return shown if not shown.is_empty() else _mark_hover_line.shown_nodes()


## The first usable target that carries this rules command (for tests and for a held button).
func target_for(command: Dictionary) -> Dictionary:
	for target: Dictionary in targets():
		if target.has("cmd") and (target["cmd"] as Dictionary) == command:
			return target
	return {}


func target_of_kind(kind: String) -> Dictionary:
	for target: Dictionary in targets():
		if String(target["kind"]) == kind:
			return target
	return {}


## Left click on what the view points at.
func click() -> bool:
	return activate(_hover)


func hovered() -> Dictionary:
	return _hover


## Use a target. Returns false when it is not (or no longer) usable.
func activate(target: Dictionary) -> bool:
	if target.is_empty():
		return false
	if target.has("act"):
		match String(target["act"]):
			"lid":
				# The lid comes off by a drag (`drag_start`), not by a click.
				return false
			"lift":
				if rules == null or _deck_travel >= 1.0 or _deck_lifting():
					return false
				if not mirror:
					_unpack()
				net_out.emit(&"unpack", [], 0)
			"open":
				if mirror:
					net_out.emit(&"open", [], 0)
				else:
					asked_by = my_id
					open_requested.emit()
			"pack":
				if mirror:
					net_out.emit(&"pack", [], 0)
				else:
					asked_by = my_id
					pack_requested.emit()
			"sheet":
				_read_rules()
				rules_sheet_requested.emit()
			"select":
				_selected_slot = int(target["slot"])
				_show_marks()
			"mark":
				if not _marked.has(int(target["slot"])):
					_marked.append(int(target["slot"]))
				_show_marks()
		return true
	if rules == null or local_seat < 0:
		return false
	var ok: bool = rules.request(local_seat, target["cmd"])
	if ok:
		_reach(local_seat, target["pos"])
		_clear_marks()
	return ok


## Right click on `target` (default: what the view points at): mark or unmark an own card for a
## swap of several cards, drop the marks or the selection, or leave a power unused.
func secondary(target: Dictionary = {}) -> bool:
	if rules == null or local_seat < 0:
		return false
	var under: Dictionary = target if not target.is_empty() else _hover
	if String(under.get("alt", "")) == "mark":
		var slot: int = int(under["slot"])
		if _marked.has(slot):
			_marked.erase(slot)
		else:
			_marked.append(slot)
		_show_marks()
		return true
	if not _marked.is_empty():
		_clear_marks()
		return true
	if _selected_slot != -1:
		_selected_slot = -1
		_show_marks()
		return true
	if rules.phase == CardGameRules.Phase.PLAY and rules.current_seat == local_seat and rules.step == CardGameRules.Step.POWER:
		return rules.request(local_seat, {"cmd": "skip_power"})
	return false


func can_skip() -> bool:
	return rules != null and local_seat >= 0 and rules.phase == CardGameRules.Phase.PLAY and rules.current_seat == local_seat \
			and rules.step == CardGameRules.Step.POWER


## The power the local player would use by discarding the card just drawn, or NONE.
func _held_power() -> CardDeck.Power:
	if rules == null or local_seat < 0 or rules.current_seat != local_seat or rules.step != CardGameRules.Step.HOLD_DECK:
		return CardDeck.Power.NONE
	var held: int = int(rules.view_for(local_seat)["held"])
	return CardDeck.power(held) if held != CardDeck.NO_CARD else CardDeck.Power.NONE


## One short line: what the table waits for.
func status_text() -> String:
	if rules == null:
		if _dragging:
			return "Táhni víko nahoru"
		if _lid_by != 0 and _lid_by != my_id:
			return "Víko už někdo sundává"
		return "Karty čekají v krabičce. Sundej víko" if box_on_table() else "Na stole chybí krabička s kartami"
	if _deck_travel < 1.0:
		return "Vyndej hru z krabičky"
	var me: int = local_seat
	match rules.phase:
		CardGameRules.Phase.BOXED:
			return "Zamíchej balíček"
		CardGameRules.Phase.DEAL:
			return "Rozdej karty (podrž [LTM] na balíčku)"
		CardGameRules.Phase.PEEK:
			return "Podívej se na dvě své karty" if me >= 0 and rules.peeks_left(me) > 0 else "Ostatní si prohlížejí karty"
		CardGameRules.Phase.PLAY:
			if rules.current_seat != me:
				return "Hraje %s" % seat_name(rules.current_seat)
			match rules.step:
				CardGameRules.Step.CHOOSE:
					if rules.deck_count() == 1:
						return "V balíčku je poslední karta: kdo ji lízne, ukončí kolo"
					return "Jsi na tahu" if rules.caller == -1 else "Tvůj poslední tah"
				CardGameRules.Step.HOLD_DECK, CardGameRules.Step.HOLD_DISCARD:
					if _marked.size() == 1:
						return STATUS_ONE_MARKED
					if _marked.size() >= 2:
						return STATUS_MARKED % _marked.size()
					match _held_power():
						CardDeck.Power.PEEK_OWN:
							return "KUK: odhoď ji a podíváš se na svou kartu"
						CardDeck.Power.PEEK_OTHER:
							return "ŠPEH: odhoď ji a podíváš se na cizí kartu"
						CardDeck.Power.SWAP:
							return "VÝMĚNA: odhoď ji a vyměníš svou kartu za cizí"
					if rules.step == CardGameRules.Step.HOLD_DECK:
						return "Vyměň kartu za jednu svou, nebo ji odhoď. %s" % STATUS_SETS
					return "Vyměň kartu za jednu svou. %s" % STATUS_SETS
				CardGameRules.Step.POWER:
					match rules.pending_power:
						CardDeck.Power.PEEK_OWN:
							return "KUK: podívej se na jednu svou kartu"
						CardDeck.Power.PEEK_OTHER:
							return "ŠPEH: podívej se na cizí kartu"
						CardDeck.Power.SWAP:
							return "VÝMĚNA: vyměň svou kartu za cizí"
		CardGameRules.Phase.REVEAL:
			var mine_left: bool = me >= 0 and not targets().filter(func(t: Dictionary) -> bool: return String(t["kind"]) == "slot").is_empty()
			var why: String = "Balíček došel, kolo končí. " if rules.deck_ran_out else ""
			return why + ("Otoč své karty" if mine_left else "Ostatní otáčejí karty")
		CardGameRules.Phase.SCORE:
			if rules.storm_seat != -1:
				return "Bouřka! %s: 0, ostatní 50. Zapiš skóre do bloku" % seat_name(rules.storm_seat)
			return "Zapiš skóre do bloku"
		CardGameRules.Phase.ROUND_DONE:
			if not _dropped.is_empty():
				var lucky_names: PackedStringArray = PackedStringArray()
				for lucky: int in _dropped:
					lucky_names.append(seat_name(lucky))
				return "Přesně 100: %s %s na 50. Seber karty na další kolo" % [" a ".join(lucky_names), "padá" if lucky_names.size() == 1 else "padají"]
			return "Seber karty na další kolo"
		CardGameRules.Phase.GAME_OVER:
			var names: PackedStringArray = PackedStringArray()
			for winner: int in rules.winners:
				names.append(seat_name(winner))
			return "%s %s. Seber karty na novou hru" % ["Vyhrává" if names.size() == 1 else "Vyhrávají", " a ".join(names)]
	return ""


func seat_name(seat: int) -> String:
	return String(_seats[seat]["name"]) if seat >= 0 and seat < _seats.size() else ""


# --------------------------------------------------------------------------------------------
# Time: NPC turns and faces
# --------------------------------------------------------------------------------------------

func tick(delta: float) -> void:
	_tick_lid(delta)
	if mirror and _box != null and is_instance_valid(_box) and owns_box():
		# The host's box lies at another place now: this one does not follow it.
		_box._following = false
	if rules == null:
		return
	for seat: int in _moods.keys():
		_moods[seat] -= delta
		if _moods[seat] <= 0.0:
			_moods.erase(seat)
			var player_rig: CharacterRig = _seats[seat]["rig"]
			if player_rig != null and not bool(_seats[seat].get("npc", false)):
				player_rig.set_expression(CharacterRig.ExpressionState.NEUTRAL)
	# Between events a friend's face follows its mood.
	for seat: int in range(_seats.size()):
		if _moods.has(seat) or not bool(_seats[seat].get("npc", false)):
			continue
		var rig: CharacterRig = _seats[seat]["rig"]
		var face: CharacterRig.ExpressionState = _mood_face(seat)
		if rig != null and rig.get_expression() != face:
			rig.set_expression(face)
	_npc_cooldown -= delta * pace
	if _npc_cooldown > 0.0:
		return
	for seat: int in range(_seats.size()):
		var brain: CardGameAI = _seats[seat]["brain"]
		if brain == null:
			continue
		var command: Dictionary = brain.next_command(rules.view_for(seat))
		if command.is_empty():
			continue
		_busy(_rng.randf_range(0.45, 1.0))
		if not rules.request(seat, command):
			npc_refusals += 1
			push_warning("CardTable: NPC command %s refused: %s" % [JSON.stringify(command), rules.last_error])
		return


## NPCs wait at least this long before the next move (the running animation plus a breath).
func _busy(seconds: float) -> void:
	_npc_cooldown = maxf(_npc_cooldown, seconds)


## Shows an expression on an NPC's face for a while (a friend's answer, say); then the resting face returns.
func show_face(seat: int, expression: CharacterRig.ExpressionState, seconds: float) -> void:
	_set_face(seat, expression, seconds)


func _mood_face(seat: int) -> CharacterRig.ExpressionState:
	if not resting_face.is_valid():
		return CharacterRig.ExpressionState.NEUTRAL
	var face: int = resting_face.call(seat)
	return face as CharacterRig.ExpressionState


## The table moves the faces and the eyes of everybody but the local player.
func _shows_face(seat: int) -> bool:
	return bool(_seats[seat].get("npc", false)) or seat != local_seat


func _set_face(seat: int, expression: CharacterRig.ExpressionState, seconds: float = 0.0) -> void:
	if seat < 0 or seat >= _seats.size() or not _shows_face(seat):
		return
	var rig: CharacterRig = _seats[seat]["rig"]
	if rig == null:
		return
	rig.set_expression(expression)
	if seconds > 0.0:
		_moods[seat] = seconds


# --------------------------------------------------------------------------------------------
# Showing what the rules said
# --------------------------------------------------------------------------------------------

func _on_event(event: Dictionary) -> void:
	for seat: Dictionary in _seats:
		if seat["brain"] != null:
			(seat["brain"] as CardGameAI).observe(event)
	match String(event["type"]):
		"shuffle":
			_refresh_piles()
			_wiggle(_deck_stack)
			_wiggle(_deck_top)
			_sound(&"shuffle", _pile_pos(true))
			_reach(int(event["seat"]), _pile_pos(true))
			_busy(0.8)
		"deal":
			var seat: int = event["seat"]
			var slot: int = event["slot"]
			var card: MeshInstance3D = _new_card(CardArt.BLANK)
			card.global_transform = _deck_top.global_transform
			_cards[seat][slot] = card
			_refresh_piles()
			_fly(card, _slot_xform(seat, slot, false), DEAL_SEC, 0.05)
			_sound(&"card_slide", _pile_pos(true), -4.0)
			_reach(int(event["dealer"]), _pile_pos(true))
			_busy(DEAL_SEC)
		"first_discard":
			# The dealer turns the top card of the deck over next to it.
			var first: MeshInstance3D = _new_card(int(event["card"]))
			first.global_transform = _deck_top.global_transform
			_set_pile(_deck_stack, _deck_top, rules.deck_count(), true)
			_fly(first, _pile_top_xform(false), MOVE_SEC, 0.07, _landed_on_discard.bind(first))
			_sound(&"card_flip", _pile_pos(true))
			_reach(int(event["dealer"]), _pile_pos(true))
			_busy(MOVE_SEC + 0.3)
		"peek":
			_show_slot(int(event["seat"]), int(event["slot"]), int(event["seat"]))
			_sound(&"card_flip", _slot_pos(int(event["seat"]), int(event["slot"])), -6.0)
			_busy(0.5)
		"turn":
			_clear_marks()
			_look_at(_seats[int(event["seat"])]["eye"])
		"draw":
			var who: int = event["seat"]
			_held = _new_card(CardArt.BLANK)
			_held.global_transform = _deck_top.global_transform
			_refresh_piles()
			_to_hand(who, _held, _pile_pos(true))
			_sound(&"card_slide", _pile_pos(true))
			_look_at(_pile_pos(true))
			_busy(MOVE_SEC + 0.5)
		"take":
			var taker: int = event["seat"]
			_held = _new_card(int(event["card"]))
			_held.global_transform = _discard_top.global_transform
			_refresh_piles()
			_to_hand(taker, _held, _pile_pos(false))
			_sound(&"card_slide", _pile_pos(false))
			_look_at(_pile_pos(false))
			_busy(MOVE_SEC + 0.5)
		"swap":
			var owner_seat: int = event["seat"]
			var owner_slot: int = event["slot"]
			var old: MeshInstance3D = _cards[owner_seat][owner_slot]
			old.mesh = CardArt.card_mesh(int(event["discarded"]))
			_fly(old, _pile_top_xform(false), MOVE_SEC, 0.07, _landed_on_discard.bind(old))
			var placed: MeshInstance3D = _held
			_held = null
			# A card from the discard pile lies face up for everybody.
			placed.mesh = CardArt.card_mesh(int(event["card"]) if bool(event["from_discard"]) else CardArt.BLANK)
			_cards[owner_seat][owner_slot] = placed
			_from_hand(owner_seat, placed, _row_xform(owner_seat, owner_slot), MOVE_SEC, 0.03)
			_sound(&"card_slide", _slot_pos(owner_seat, owner_slot))
			_look_at(_slot_pos(owner_seat, owner_slot))
			_busy(MOVE_SEC + 0.3)
		"discard":
			var thrown: MeshInstance3D = _held
			_held = null
			thrown.mesh = CardArt.card_mesh(int(event["card"]))
			_from_hand(int(event["seat"]), thrown, _pile_top_xform(false), MOVE_SEC, 0.05, _landed_on_discard.bind(thrown))
			_sound(&"card_slide", _pile_pos(false), -3.0)
			_look_at(_pile_pos(false))
			_busy(MOVE_SEC + 0.4)
		"power_peek":
			var target: int = event["target"]
			_show_slot(target, int(event["slot"]), int(event["seat"]))
			_reach(int(event["seat"]), _slot_pos(target, int(event["slot"])))
			_sound(&"card_flip", _slot_pos(target, int(event["slot"])), -6.0)
			if target != int(event["seat"]):
				_set_face(target, CharacterRig.ExpressionState.SUSPICIOUS, 2.2)
			_busy(SHOW_SEC * 0.6)
		"power_swap":
			var a_seat: int = event["seat"]
			var a_slot: int = event["slot"]
			var b_seat: int = event["target"]
			var b_slot: int = event["target_slot"]
			var a_card: MeshInstance3D = _cards[a_seat][a_slot]
			var b_card: MeshInstance3D = _cards[b_seat][b_slot]
			_cards[a_seat][a_slot] = b_card
			_cards[b_seat][b_slot] = a_card
			# Face-up cards stay face up where they land (the rules moved the flag with the card).
			_fly(b_card, _row_xform(a_seat, a_slot), MOVE_SEC * 1.4, 0.10)
			_fly(a_card, _row_xform(b_seat, b_slot), MOVE_SEC * 1.4, 0.06)
			_sound(&"card_slide", _slot_pos(b_seat, b_slot))
			_reach(a_seat, _slot_pos(b_seat, b_slot))
			_look_at(_slot_pos(b_seat, b_slot))
			_set_face(b_seat, CharacterRig.ExpressionState.SUSPICIOUS, 2.2)
			_clear_marks()
			_busy(MOVE_SEC * 1.4 + 0.3)
		"set_shown":
			# The named cards are turned over for everybody, lifted a little.
			var show_seat: int = event["seat"]
			var show_slots: Array = event["slots"]
			var show_cards: Array = event["cards"]
			var toward: Vector3 = -(_seats[show_seat]["dir"] as Vector3)
			for index: int in range(show_slots.size()):
				var slot_index: int = int(show_slots[index])
				var lifted: MeshInstance3D = _cards[show_seat][slot_index]
				lifted.mesh = CardArt.card_mesh(int(show_cards[index]))
				_fly(lifted, _flat(_slot_pos(show_seat, slot_index) + Vector3.UP * 0.012, toward, true), 0.3, 0.04)
			_reach(show_seat, _slot_pos(show_seat, int(show_slots[0])))
			_sound(&"card_flip", _slot_pos(show_seat, int(show_slots[0])))
			_look_at(_slot_pos(show_seat, int(show_slots[0])))
		"set_matched":
			# Equal cards: they go to the discard pile, the held card takes the first named place, the row closes up.
			var set_seat: int = event["seat"]
			var named: Array = event["slots"]
			var row: Array = _cards[set_seat]
			var gone: Array[MeshInstance3D] = []
			for slot_value: Variant in named:
				gone.append(row[int(slot_value)])
			var kept: MeshInstance3D = _held
			_held = null
			kept.mesh = CardArt.card_mesh(int(event["card"]) if bool(event["from_discard"]) else CardArt.BLANK)
			row[int(named[0])] = kept
			var removed: Array = named.slice(1)
			removed.sort()
			removed.reverse()
			for slot_value: Variant in removed:
				row.remove_at(int(slot_value))
			var wait: float = SHOW_SEC * 0.7
			for thrown_card: MeshInstance3D in gone:
				_fly_later(thrown_card, wait, _pile_top_xform(false), MOVE_SEC, 0.07, _landed_on_discard.bind(thrown_card))
			_relayout_row(set_seat, wait)
			_set_face(set_seat, CharacterRig.ExpressionState.SMILE, 2.0)
			_busy(wait + MOVE_SEC + 0.4)
		"set_failed":
			# Not equal: the named cards go back and stay face up, the held card joins the end of the row,
			# and after three or more wrong cards a penalty card comes from the deck.
			var grown_seat: int = event["seat"]
			var extra: MeshInstance3D = _held
			_held = null
			extra.mesh = CardArt.card_mesh(int(event["card"]) if bool(event["from_discard"]) else CardArt.BLANK)
			(_cards[grown_seat] as Array).append(extra)
			if bool(event.get("penalty", false)):
				var penalty: MeshInstance3D = _new_card(CardArt.BLANK)
				penalty.global_transform = _deck_top.global_transform
				(_cards[grown_seat] as Array).append(penalty)
				_refresh_piles()
				_sound(&"card_slide", _pile_pos(true))
			var pause: float = SHOW_SEC * 0.7
			_relayout_row(grown_seat, pause)
			_set_face(grown_seat, CharacterRig.ExpressionState.SHOCK, 2.0)
			_busy(pause + MOVE_SEC + 0.4)
		"call":
			var who_called: int = event["seat"]
			var spot: Vector3 = _center + (_seats[who_called]["dir"] as Vector3) * 0.27
			_fly(_bell, _flat(spot, -_local_dir, true), 0.45, 0.06)
			_wiggle(_bell)
			_sound(&"bell", spot)
			_reach(who_called, _bell.global_position)
			_look_at(spot)
			_set_face(who_called, CharacterRig.ExpressionState.SMILE, 2.5)
			_busy(1.0)
		"reveal":
			var shown: MeshInstance3D = _cards[int(event["seat"])][int(event["slot"])]
			shown.mesh = CardArt.card_mesh(int(event["card"]))
			_fly(shown, _slot_xform(int(event["seat"]), int(event["slot"]), true), 0.32, 0.05)
			_sound(&"card_flip", _slot_pos(int(event["seat"]), int(event["slot"])), -2.0)
			_reach(int(event["seat"]), _slot_pos(int(event["seat"]), int(event["slot"])))
			_busy(0.3)
		"round_result":
			var sums: PackedInt32Array = event["sums"]
			var lowest: int = sums[0]
			for sum: int in sums:
				lowest = mini(lowest, sum)
			var storm: int = int(event.get("storm", -1))
			for seat_index: int in range(sums.size()):
				if storm != -1:
					_set_face(seat_index, CharacterRig.ExpressionState.SMILE if seat_index == storm else CharacterRig.ExpressionState.SHOCK, 3.5)
				elif seat_index == int(event["penalised"]):
					_set_face(seat_index, CharacterRig.ExpressionState.SHOCK, 3.5)
				elif sums[seat_index] == lowest:
					_set_face(seat_index, CharacterRig.ExpressionState.SMILE, 3.5)
		"score_written":
			_dropped = event.get("dropped", PackedInt32Array())
			for lucky: int in _dropped:
				_set_face(lucky, CharacterRig.ExpressionState.SMILE, 3.5)
			_update_pad()
			_wiggle(_pad)
			_reach(int(event["seat"]), _pad.global_position)
			# The pencil goes over the pad for a moment, as if it wrote the score, and comes back.
			_fly(_pencil, _pencil_over_pad(), 0.25, 0.03, Callable(), 0.6, _pencil_home())
		"game_over":
			for winner: int in event["winners"]:
				_set_face(winner, CharacterRig.ExpressionState.SMILE, 8.0)
			_update_pad()
		"collected":
			_dropped = PackedInt32Array()
			for row: Array in _cards:
				for slot_index: int in range(row.size()):
					var gathered: MeshInstance3D = row[slot_index]
					if gathered != null:
						_fly(gathered, _pile_top_xform(true), MOVE_SEC, 0.04, gathered.queue_free)
					row[slot_index] = null
				# Rows changed length during the round; the next deal starts from full rows again.
				row.resize(rules.cards_per_seat())
			_fly(_bell, _flat(_bell_home(), -_local_dir, true), 0.4, 0.05)
			_sound(&"card_slide", _pile_pos(true), -2.0)
			_reach(int(event["seat"]), _pile_pos(true))
			_refresh_piles()
			_update_pad()


func _on_secret(seat: int, event: Dictionary) -> void:
	var brain: CardGameAI = _seats[seat]["brain"]
	if brain != null:
		brain.learn(event)
		if event.has("card") and String(event["type"]) != "placed":
			_tell(seat, int(event["card"]))
	if seat != local_seat:
		return
	match String(event["type"]):
		"peek":
			var card: MeshInstance3D = _cards[int(event["owner"])][int(event["slot"])]
			if card != null:
				card.mesh = CardArt.card_mesh(int(event["card"]))
		"draw":
			if _held != null:
				_held.mesh = CardArt.card_mesh(int(event["card"]))


## An NPC's face may give away what it just saw.
func _tell(seat: int, card: int) -> void:
	if _rng.randf() > 0.6:
		return
	var value: int = CardDeck.value(card)
	if value <= 2:
		_set_face(seat, CharacterRig.ExpressionState.SMILE, 1.6)
	elif value >= 11:
		_set_face(seat, CharacterRig.ExpressionState.SUSPICIOUS, 1.6)


func _landed_on_discard(card: MeshInstance3D) -> void:
	card.queue_free()
	_refresh_piles()
	_sound(&"card_tap", _pile_pos(false))


## Plays one of the game's `SOUNDS` where it happens on the table: the next free player of a small
## pool (so a card does not cut off the ringing bell), one of the sound's files and a slightly
## different pitch each time (the bell keeps its note).
## Counts it in `sounds_played`.
func _sound(sound: StringName, at: Vector3, volume_db: float = 0.0) -> void:
	var streams: Array = SOUNDS[sound]
	if _sound_players.is_empty():
		for index: int in range(SOUND_PLAYERS):
			var created: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
			created.name = "Sound%d" % index
			created.unit_size = 1.0                 # louder close by, a little softer across the table
			created.attenuation_filter_db = 0.0     # no air damping over a table
			add_child(created)
			_sound_players.append(created)
	var chosen: int = _next_sound_player
	for step: int in range(_sound_players.size()):
		var index: int = (_next_sound_player + step) % _sound_players.size()
		if not _sound_players[index].playing:
			chosen = index
			break
	var player: AudioStreamPlayer3D = _sound_players[chosen]
	_next_sound_player = (chosen + 1) % _sound_players.size()
	player.stream = streams[_sound_rng.randi() % streams.size()]
	player.pitch_scale = 1.0 if sound == &"bell" else _sound_rng.randf_range(0.93, 1.07)
	player.volume_db = volume_db
	player.global_position = at
	player.play()
	sounds_played[sound] = int(sounds_played.get(sound, 0)) + 1


## A card on the table is lifted so that `viewer` sees its face, then put back face down.
func _show_slot(seat: int, slot: int, viewer: int) -> void:
	var card: MeshInstance3D = _cards[seat][slot]
	if card == null:
		return
	var home: Transform3D = _rest_xform(seat, slot)
	var shown: Transform3D
	if viewer == local_seat:
		# An own card rises above its place in the row, so two cards looked at one after the other
		# stand side by side. Somebody else's card comes to the middle.
		var side: float = -0.03
		if seat == local_seat:
			side = (_slot_pos(seat, slot) - _center).dot(_right_of(_local_dir)) * LOOK_SPREAD
		shown = _facing(_before_eyes(0.37, side, -0.01), _view.origin)
	else:
		shown = _facing(_slot_pos(seat, slot) + Vector3.UP * 0.12, _seats[viewer]["eye"])
	_look_at(_slot_pos(seat, slot))
	var turn_back: Callable = func() -> void: card.mesh = CardArt.card_mesh(_resting_face(card))
	_fly(card, shown, 0.3, 0.0, Callable(), SHOW_SEC / pace, home, turn_back)


func _refresh_piles() -> void:
	if rules == null:
		return
	_set_pile(_deck_stack, _deck_top, rules.deck_count(), true)
	_set_pile(_discard_stack, _discard_top, rules.discard_count(), false)
	if rules.discard_count() > 0:
		_discard_top.mesh = CardArt.card_mesh(rules.discard_top())


func _set_pile(stack: MeshInstance3D, top: MeshInstance3D, count: int, is_deck: bool) -> void:
	stack.visible = count > 1
	top.visible = count > 0
	var height: float = maxf(float(count - 1) * CARD_STEP, 0.0001)
	var base: Vector3 = _pile_pos(is_deck)
	stack.global_transform = _flat(base + Vector3.UP * (height * 0.5), -_local_dir, true).scaled_local(Vector3(1.0, height, 1.0))
	stack.set_instance_shader_parameter(&"cards", float(count))
	top.global_transform = _flat(base + Vector3.UP * (height + SURFACE_GAP), -_local_dir, not is_deck)


# --------------------------------------------------------------------------------------------
# Places on the table
# --------------------------------------------------------------------------------------------

func _right_of(dir: Vector3) -> Vector3:
	return Vector3.UP.cross(dir)


## A point on the table: `right` and `near` metres from the centre as the local seat sees it.
func _spot(right: float, near: float) -> Vector3:
	return _center + _right_of(_local_dir) * right + _local_dir * near


func _on_top(point: Vector3) -> Vector3:
	return Vector3(point.x, _center.y, point.z)


func _bell_home() -> Vector3:
	return _spot(0.0, -0.17)


func _bell_rest() -> Transform3D:
	return _flat(_bell_home(), -_local_dir, true)


func _pad_home() -> Transform3D:
	return _flat(_spot(PAD_SPOT.x, PAD_SPOT.y), -_local_dir, true)


func _sheet_home() -> Transform3D:
	return _flat(_spot(SHEET_SPOT.x, SHEET_SPOT.y), -_local_dir, true)


## The pencil at rest right of the pad: lying on the table, the tip away from the local seat.
func _pencil_home() -> Transform3D:
	return _flat(_spot(PENCIL_SPOT.x, PENCIL_SPOT.y) + Vector3.UP * PENCIL_RADIUS, (-_local_dir).rotated(Vector3.UP, PENCIL_TURN), true)


## The pencil writing: turned as at home, the tip down by `PENCIL_WRITE_TILT` and `PENCIL_WRITE_LIFT`
## above the pad's middle. (With the middle of the pencil there, the tip would go through the pad.)
func _pencil_over_pad() -> Transform3D:
	var tilted: Basis = _pencil_home().basis * Basis(Vector3.RIGHT, -PENCIL_WRITE_TILT)
	var tip: Vector3 = _pad.global_position + Vector3.UP * PENCIL_WRITE_LIFT
	return Transform3D(tilted, tip - tilted * Vector3(0.0, 0.0, -PENCIL_HALF))


## Bottom middle of a pile. The deck lies in the box until it is taken out (`_deck_travel`): it rises
## straight out of its well, then goes to its place on the table.
func _pile_pos(is_deck: bool) -> Vector3:
	var on_table: Vector3 = _spot(-PILE_OFFSET if is_deck else PILE_OFFSET, 0.0)
	if not is_deck or _deck_travel >= 1.0 or _box_look == null:
		return on_table
	return _box_path((_box_look.global_transform * _box_look.spot(&"deck")).origin, on_table, _deck_travel, BOX_LIFT)


func _pile_top_xform(is_deck: bool) -> Transform3D:
	var count: int = rules.deck_count() if is_deck else rules.discard_count()
	return _flat(_pile_pos(is_deck) + Vector3.UP * (float(count) * CARD_STEP + SURFACE_GAP), -_local_dir, not is_deck)


## Middle of a card place. A row is centred in front of its seat, whatever its length; a long row
## is squeezed so that it stays clear of the pad and the rules sheet (the cards then overlap a little).
func _slot_pos(seat: int, slot: int) -> Vector3:
	var dir: Vector3 = _seats[seat]["dir"]
	var count: int = _row_count(seat)
	var step: float = _row_step(seat)
	var lift: float = float(slot) * OVERLAP_LIFT if step < CardArt.CARD_SIZE.x + 0.002 else 0.0
	return _center + dir * ROW_RADIUS + _right_of(dir) * ((float(slot) - float(count - 1) * 0.5) * step) \
			+ Vector3.UP * (SURFACE_GAP + lift)


## Cards in a seat's row as the table lays it out (at least 1).
func _row_count(seat: int) -> int:
	var count: int = (_cards[seat] as Array).size() if seat < _cards.size() else rules.cards_per_seat()
	return maxi(count, 1)


## Distance between the middles of two neighbouring cards of a seat's row.
func _row_step(seat: int) -> float:
	return minf(SLOT_STEP, ROW_SPAN / float(maxi(_row_count(seat) - 1, 1)))


## Where the pointer goes to click a row card: the middle of the part of it that shows. In a squeezed
## row the next card lies over the side of this one that faces it, so that is the other side; the
## last card and a card of a row that is not squeezed show whole.
func slot_aim(seat: int, slot: int) -> Vector3:
	var covered: float = CardArt.CARD_SIZE.x - _row_step(seat)
	if covered <= 0.0 or slot >= _row_count(seat) - 1:
		return _slot_pos(seat, slot)
	return _slot_pos(seat, slot) - _right_of(_seats[seat]["dir"]) * (covered * 0.5)


func _slot_xform(seat: int, slot: int, face_up: bool) -> Transform3D:
	return _flat(_slot_pos(seat, slot), -(_seats[seat]["dir"] as Vector3), face_up)


## Where a card rests in its row: face up when the rules say everybody sees it.
func _row_xform(seat: int, slot: int) -> Transform3D:
	return _slot_xform(seat, slot, rules != null and slot < rules.row_size(seat) and rules.is_revealed(seat, slot))


## The face a card in a row shows while it rests: its own face when it lies face up, otherwise none.
func _resting_face(card: MeshInstance3D) -> int:
	if rules == null:
		return CardArt.BLANK
	for seat: int in range(_cards.size()):
		var slot: int = (_cards[seat] as Array).find(card)
		if slot != -1 and slot < rules.row_size(seat) and rules.is_revealed(seat, slot):
			return rules.revealed_card(seat, slot)
	return CardArt.BLANK


## Every card of a row goes to its place (after the row got shorter or longer), after `delay` seconds.
func _relayout_row(seat: int, delay: float) -> void:
	var row: Array = _cards[seat]
	for slot: int in range(row.size()):
		var card: MeshInstance3D = row[slot]
		if card == null:
			continue
		var settle: Callable = func() -> void: card.mesh = CardArt.card_mesh(_resting_face(card))
		_fly_later(card, delay, _row_xform(seat, slot), MOVE_SEC, 0.03, settle)


func _clear_marks() -> void:
	_marked.clear()
	_selected_slot = -1
	_mark_line.clear()
	_lift_marked()
	_set_hover(_hover)


## The selection outline around every marked own card and the own card selected for a swap.
func _show_marks() -> void:
	var cards: Array[Node3D] = []
	var slots: Array = _marked.duplicate()
	if _selected_slot != -1 and not slots.has(_selected_slot):
		slots.append(_selected_slot)
	for slot: Variant in slots:
		cards.append_array(nodes_of({"kind": "slot", "seat": local_seat, "slot": int(slot)}))
	_mark_line.show_on(cards)
	_lift_marked()
	_set_hover(_hover)


## An own card marked for a swap of several cards, or the own card selected for a swap.
func _is_marked(seat: int, slot: int) -> bool:
	return seat >= 0 and seat == local_seat and (_marked.has(slot) or slot == _selected_slot)


## How much higher than its place in the row a card lies: a marked card stands out, also when the
## pointer is on it (v10 play test), unless the row is squeezed.
func _mark_lift(seat: int, slot: int) -> float:
	return MARK_LIFT if _is_marked(seat, slot) and _row_step(seat) >= CardArt.CARD_SIZE.x + 0.002 else 0.0


## Where a row card rests now: its place in the row, a little higher while it is marked.
func _rest_xform(seat: int, slot: int) -> Transform3D:
	return _row_xform(seat, slot).translated(Vector3.UP * _mark_lift(seat, slot))


## Marked own cards rise above their places in the row, the others settle back. Only a card that rests
## at one of the two places moves: one that is on its way somewhere (a flight, or the pause before one)
## is left alone and ends where that goes.
func _lift_marked() -> void:
	if rules == null or local_seat < 0 or local_seat >= _cards.size():
		return
	var row: Array = _cards[local_seat]
	for slot: int in range(row.size()):
		var card: MeshInstance3D = row[slot]
		if card == null or not is_instance_valid(card) or _flying(card):
			continue
		var low: Transform3D = _row_xform(local_seat, slot)
		var high: Transform3D = low.translated(Vector3.UP * MARK_LIFT)
		var lifted: bool = _mark_lift(local_seat, slot) > 0.0
		if card.global_transform.is_equal_approx(low if lifted else high):
			_fly(card, high if lifted else low, MARK_SEC, 0.0)


## Where a seat holds the card it drew: in its right hand. A seat without a body holds it in the air.
func _hold_xform(seat: int) -> Transform3D:
	var dir: Vector3 = _seats[seat]["dir"]
	var hold: CharacterCardHold = _hand(seat)
	if hold != null:
		return hold_place(hold, _center, dir, seat == local_seat)
	if seat == local_seat:
		# In a zoomed view the card is held higher, clear of the own row at the bottom of the picture.
		return _facing(_before_eyes(0.43, 0.22, -0.075 + 0.33 * (1.0 - _view_spread)), _view.origin)
	return _facing(_center + dir * 0.61 + Vector3.UP * 0.19, _seats[seat]["eye"])


## The card hold of the character on a seat, or null for a seat without a body.
func _hand(seat: int) -> CharacterCardHold:
	if seat < 0 or seat >= _seats.size():
		return null
	var rig: CharacterRig = _seats[seat]["rig"]
	return rig.card_hold() if rig != null and is_instance_valid(rig) else null


## A card goes from where it lies (near `from_point`) into the hand of a seat: the hand comes to
## meet it and lifts it to where the seat holds a card.
func _to_hand(seat: int, card: MeshInstance3D, from_point: Vector3) -> void:
	var hold: CharacterCardHold = _hand(seat)
	if hold == null:
		_fly(card, _hold_xform(seat), MOVE_SEC, 0.05)
		_reach(seat, from_point)
		return
	_let_go(card)
	hold.card = card
	hold.goal = card.global_transform
	var tween: Tween = card.create_tween()
	card.set_meta(&"tween", tween)
	tween.tween_method(_step_to_hand.bind(hold, card.global_transform, _hold_xform(seat)), 0.0, 1.0, MOVE_SEC / pace)


func _step_to_hand(amount: float, hold: CharacterCardHold, from: Transform3D, to: Transform3D) -> void:
	hold.goal = _between(from, to, amount, 0.05)
	hold.weight = amount
	hold.attach = smoothstep(0.25, 1.0, amount)


## A card leaves the hand of a seat for `to`: the hand carries it as far as the arm reaches and comes back.
func _from_hand(seat: int, card: MeshInstance3D, to: Transform3D, seconds: float, arc: float, then: Callable = Callable()) -> void:
	var hold: CharacterCardHold = _hand(seat)
	if hold == null or hold.card != card:
		_fly(card, to, seconds, arc, then)
		_reach(seat, to.origin)
		return
	if card.has_meta(&"tween"):
		var running: Tween = card.get_meta(&"tween")
		if running != null and running.is_valid():
			running.kill()
	var tween: Tween = card.create_tween()
	card.set_meta(&"tween", tween)
	tween.tween_method(_step_from_hand.bind(hold, hold.goal, to, arc), 0.0, 1.0, seconds / pace)
	tween.tween_callback(_arrive.bind(card, to))
	if then.is_valid():
		tween.tween_callback(then)


func _step_from_hand(amount: float, hold: CharacterCardHold, from: Transform3D, to: Transform3D, arc: float) -> void:
	hold.goal = _between(from, to, amount, arc)
	hold.attach = 1.0 - smoothstep(0.15, 0.7, amount)
	hold.weight = 1.0 - smoothstep(0.5, 1.0, amount)


## The end of the way out of a hand. The hold places the card only once a frame, after the tweens,
## so the last step is made here: the card lies exactly at `to` before the hand lets go.
func _arrive(card: Node3D, to: Transform3D) -> void:
	card.global_transform = to
	_let_go(card)


## Whoever holds `card` lets it go: the card stays where it is, the hand goes back to rest.
func _let_go(card: Node3D) -> void:
	for seat: int in range(_seats.size()):
		var hold: CharacterCardHold = _hand(seat)
		if hold == null or hold.card != card:
			continue
		hold.card = null
		hold.attach = 0.0
		if hold.weight > 0.0:
			hold.create_tween().tween_property(hold, "weight", 0.0, 0.3 / pace)


## A place in front of the local player's eyes: `depth` ahead, `side` to the right and `up`, measured
## in the view at rest. In a zoomed view the place keeps its spot on the screen; it moves away from
## the eyes, so what is held there grows less than the table does.
func _before_eyes(depth: float, side: float, up: float) -> Vector3:
	return _view.origin - _view.basis.z * (depth / _view_spread) + (_view.basis.x * side + _view.basis.y * up) * _view_spread


## Lying on the table at `pos`, top edge pointing along `toward`.
static func _flat(pos: Vector3, toward: Vector3, face_up: bool) -> Transform3D:
	var z: Vector3 = -toward.normalized()
	var turned: Basis = Basis(Vector3.UP.cross(z), Vector3.UP, z)
	if not face_up:
		turned = turned * Basis(Vector3.BACK, PI)
	return Transform3D(turned, pos)


## Held up at `pos` so that somebody at `eye` sees the face, top edge up (towards `up_side`).
static func _facing(pos: Vector3, eye: Vector3, up_side: Vector3 = Vector3.UP) -> Transform3D:
	var y: Vector3 = (eye - pos).normalized()
	var up: Vector3 = up_side - y * up_side.dot(y)
	up = up.normalized() if up.length() > 0.001 else Vector3.FORWARD
	var z: Vector3 = -up
	return Transform3D(Basis(y.cross(z), y, z), pos)


# --------------------------------------------------------------------------------------------
# Movement
# --------------------------------------------------------------------------------------------

## Moves a node to `to` along a small arc. With `hold_sec` it waits there and then goes on to `back`.
func _fly(node: Node3D, to: Transform3D, seconds: float, arc: float, then: Callable = Callable(),
		hold_sec: float = 0.0, back: Transform3D = Transform3D.IDENTITY, after_back: Callable = Callable()) -> void:
	if node.has_meta(&"tween"):
		var running: Tween = node.get_meta(&"tween")
		if running != null and running.is_valid():
			running.kill()
	_let_go(node)
	var tween: Tween = node.create_tween()
	node.set_meta(&"tween", tween)
	var from: Transform3D = node.global_transform
	tween.tween_method(_step_fly.bind(node, from, to, arc), 0.0, 1.0, seconds / pace)
	if then.is_valid():
		tween.tween_callback(then)
	if hold_sec > 0.0:
		tween.tween_interval(hold_sec)
		tween.tween_method(_step_fly.bind(node, to, back, 0.0), 0.0, 1.0, 0.3 / pace)
		if after_back.is_valid():
			tween.tween_callback(after_back)


## Like `_fly`, but waits `delay` seconds first (the node stays where it is, for example turned over).
func _fly_later(node: Node3D, delay: float, to: Transform3D, seconds: float, arc: float, then: Callable = Callable()) -> void:
	# A separate timer: a movement that is still running (the lift of `set_shown`) is not cut short,
	# and the flight starts from wherever the node is when the wait is over.
	var timer: Tween = node.create_tween()
	timer.tween_interval(delay / pace)
	timer.tween_callback(func() -> void: _fly(node, to, seconds, arc, then))


func _step_fly(amount: float, node: Node3D, from: Transform3D, to: Transform3D, arc: float) -> void:
	node.global_transform = _between(from, to, amount, arc)


## The place `amount` (0..1) of the way from `from` to `to`, eased, along a small arc.
static func _between(from: Transform3D, to: Transform3D, amount: float, arc: float) -> Transform3D:
	var eased: float = smoothstep(0.0, 1.0, amount)
	var turn: Quaternion = from.basis.orthonormalized().get_rotation_quaternion().slerp(to.basis.orthonormalized().get_rotation_quaternion(), eased)
	var scale_now: Vector3 = from.basis.get_scale().lerp(to.basis.get_scale(), eased)
	return Transform3D(Basis(turn).scaled(scale_now), from.origin.lerp(to.origin, eased) + Vector3.UP * (sin(eased * PI) * arc))


func _wiggle(node: Node3D) -> void:
	var tween: Tween = create_tween()
	var rest: Vector3 = node.rotation
	tween.tween_property(node, "rotation:y", rest.y + 0.22, 0.09)
	tween.tween_property(node, "rotation:y", rest.y - 0.18, 0.12)
	tween.tween_property(node, "rotation:y", rest.y, 0.10)


func _look_at(point: Vector3) -> void:
	_gaze.global_position = point


## The seat's hand moves towards what it touches.
func _reach(seat: int, point: Vector3) -> void:
	if seat < 0 or seat >= _seats.size():
		return
	var rig: CharacterRig = _seats[seat]["rig"]
	if rig != null:
		rig.reach_towards(point, 0.55 / pace)


func _clear_cards() -> void:
	for row: Array in _cards:
		for card: MeshInstance3D in row:
			if card != null and is_instance_valid(card):
				card.queue_free()
	_cards.clear()
	if _held != null and is_instance_valid(_held):
		_held.queue_free()
	_held = null


# --------------------------------------------------------------------------------------------
# Pieces
# --------------------------------------------------------------------------------------------

func _show_pieces(shown: bool) -> void:
	for piece: Node3D in [_deck_stack, _deck_top, _discard_stack, _discard_top, _bell, _pad, _pencil, _sheet]:
		piece.visible = shown
	_hover_line.clear()
	_mark_line.clear()
	_mark_hover_line.clear()


func _new_card(face: int) -> MeshInstance3D:
	var card: MeshInstance3D = MeshInstance3D.new()
	card.mesh = CardArt.card_mesh(face)
	card.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
	add_child(card)
	return card


## The side of a pile of cards; `_set_pile()` scales it to the pile's height.
func _make_pile() -> MeshInstance3D:
	var pile: MeshInstance3D = MeshInstance3D.new()
	pile.mesh = CardArt.pile_mesh()
	pile.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
	add_child(pile)
	return pile


func _make_box(size: Vector3, color: Color, roughness: float, parent: Node3D = null, at: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	return _make_piece(mesh, color, roughness, parent, at)


func _make_piece(mesh: Mesh, color: Color, roughness: float, parent: Node3D, at: Vector3, metallic: float = 0.0) -> MeshInstance3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	var piece: MeshInstance3D = MeshInstance3D.new()
	piece.mesh = mesh
	piece.material_override = material
	piece.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
	(parent if parent != null else self as Node3D).add_child(piece)
	piece.position = at
	return piece


func _build_bell() -> void:
	_bell = Node3D.new()
	_bell.name = "Bell"
	add_child(_bell)
	var base: CylinderMesh = CylinderMesh.new()
	base.top_radius = 0.036
	base.bottom_radius = 0.040
	base.height = 0.008
	base.radial_segments = 20
	_make_piece(base, Color(0.12, 0.11, 0.10), 0.6, _bell, Vector3(0.0, 0.004, 0.0))
	var dome: SphereMesh = SphereMesh.new()
	dome.radius = 0.032
	dome.height = 0.030
	dome.is_hemisphere = true
	dome.radial_segments = 20
	dome.rings = 8
	var brass: MeshInstance3D = _make_piece(dome, Color(0.86, 0.66, 0.22), 0.32, _bell, Vector3(0.0, 0.008, 0.0), 0.25)
	(brass.material_override as StandardMaterial3D).emission_enabled = true
	(brass.material_override as StandardMaterial3D).emission = Color(0.86, 0.66, 0.22)
	(brass.material_override as StandardMaterial3D).emission_energy_multiplier = 0.08
	var knob: CylinderMesh = CylinderMesh.new()
	knob.top_radius = 0.006
	knob.bottom_radius = 0.006
	knob.height = 0.012
	knob.radial_segments = 10
	_make_piece(knob, Color(0.12, 0.11, 0.10), 0.5, _bell, Vector3(0.0, 0.043, 0.0))


## The rules: a landscape sheet folded in half, the fold on the left, lying with the cover up. The
## node's origin is the middle of the folded leaflet's underside. Each page turns on the fold (see
## `_set_sheet_open`); the print on both sides comes from `_print_sheet`.
func _build_sheet() -> void:
	_sheet = Node3D.new()
	_sheet.name = "RulesSheet"
	add_child(_sheet)
	if _page_shader == null:
		_page_shader = Shader.new()
		_page_shader.code = PAGE_SHADER
	var mesh: ArrayMesh = _page_mesh()
	_sheet_looks.clear()
	for index: int in range(4):
		var look: ShaderMaterial = ShaderMaterial.new()
		look.shader = _page_shader
		look.set_shader_parameter("print_tex", _paper)
		look.set_shader_parameter("page_width", SHEET_SIZE.x)
		_sheet_looks.append(look)
	_sheet_base = _sheet_page(mesh, SHEET_THICKNESS * 0.25, _sheet_looks[0], _sheet_looks[1])
	_sheet_cover = _sheet_page(mesh, SHEET_THICKNESS * 0.5, _sheet_looks[2], _sheet_looks[3])
	_set_sheet_open(0.0)
	_set_read_light(0.0)
	_print_sheet()


## A page of the leaflet on its hinge at the fold, `height` above the leaflet's underside.
func _sheet_page(mesh: ArrayMesh, height: float, up_look: ShaderMaterial, down_look: ShaderMaterial) -> Node3D:
	var hinge: Node3D = Node3D.new()
	_sheet.add_child(hinge)
	hinge.position = Vector3(-SHEET_SIZE.x * 0.5, height, 0.0)
	var page: MeshInstance3D = MeshInstance3D.new()
	page.mesh = mesh
	page.set_surface_override_material(0, up_look)
	page.set_surface_override_material(1, down_look)
	page.custom_aabb = AABB(Vector3(0.0, -0.01, -SHEET_SIZE.y * 0.5), Vector3(SHEET_SIZE.x, 0.02, SHEET_SIZE.y))
	page.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
	hinge.add_child(page)
	return hinge


## One page in its hinge's space: from the fold (x 0) to the free edge (x = page width), the top of
## the page towards -Z, cut in strips along the fold. Surface 0 faces up, surface 1 down; each reads
## the right way round from its own side.
static func _page_mesh() -> ArrayMesh:
	var half_length: float = SHEET_SIZE.y * 0.5
	var mesh: ArrayMesh = ArrayMesh.new()
	for side: int in range(2):
		var up: float = 1.0 if side == 0 else -1.0
		var vertices: PackedVector3Array = PackedVector3Array()
		var normals: PackedVector3Array = PackedVector3Array()
		var uvs: PackedVector2Array = PackedVector2Array()
		var indices: PackedInt32Array = PackedInt32Array()
		for column: int in range(PAGE_STRIPS + 1):
			var u: float = float(column) / float(PAGE_STRIPS)
			for far: int in range(2):
				vertices.append(Vector3(u * SHEET_SIZE.x, 0.0, -half_length if far == 0 else half_length))
				normals.append(Vector3.UP * up)
				uvs.append(Vector2(u if side == 0 else 1.0 - u, 0.0 if far == 0 else 1.0))
		for column: int in range(PAGE_STRIPS):
			var a: int = column * 2         # far edge, this column
			var b: int = a + 2              # far edge, next column
			var c: int = a + 3              # near edge, next column
			var d: int = a + 1              # near edge, this column
			indices.append_array([a, b, c, a, c, d] if side == 0 else [a, c, b, a, d, c])
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _plain_paper() -> Texture2D:
	var image: Image = Image.create(4, 4, false, Image.FORMAT_RGB8)
	image.fill(PAPER_PLAIN)
	return ImageTexture.create_from_image(image)


## Prints the leaflet: the inside (the rules in two columns, one per page, the letters as big as the
## pages allow) and the outside (the cover with the title, the back plain). Each side is drawn once
## in a 2D viewport; until then the pages show plain paper.
func _print_sheet() -> void:
	var font: Font = ThemeDB.fallback_font
	var page: Vector2 = Vector2(PRINT_PAGE_PX)
	var paragraphs: PackedStringArray = RULES_TEXT.replace("\r", "").split("\n\n")
	_rules_columns = PackedStringArray(["\n\n".join(paragraphs.slice(0, RULES_LEFT_PARAGRAPHS)),
			"\n\n".join(paragraphs.slice(RULES_LEFT_PARAGRAPHS))])
	_rules_font_px = 48
	while _rules_font_px > 10:
		var margin: float = PRINT_MARGIN * _rules_font_px
		var fits: bool = true
		for column: String in _rules_columns:
			var used: Vector2 = font.get_multiline_string_size(column, HORIZONTAL_ALIGNMENT_LEFT, page.x - 2.0 * margin, _rules_font_px)
			fits = fits and used.y <= page.y - 2.0 * margin
		if fits:
			break
		_rules_font_px -= 1
	var inside: Texture2D = await _print_spread(_paint_inside)
	var outside: Texture2D = await _print_spread(_paint_outside)
	if inside == null or outside == null:
		return
	# Bottom page: the right inner page and the back; cover page: the cover and the left inner page.
	var printed: Array[Texture2D] = [inside, outside, outside, inside]
	var halves: PackedFloat32Array = PackedFloat32Array([0.5, 0.0, 0.5, 0.0])
	for index: int in range(4):
		_sheet_looks[index].set_shader_parameter("print_tex", printed[index])
		_sheet_looks[index].set_shader_parameter("print_rect", Vector4(halves[index], 0.0, 0.5, 1.0))


## Draws one side of the leaflet (both pages, PRINT_PAGE_PX each) on paper with `painter` and returns
## it with mipmaps, or null where nothing is drawn (a run without a screen).
func _print_spread(painter: Callable) -> Texture2D:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(PRINT_PAGE_PX.x * 2, PRINT_PAGE_PX.y)
	viewport.disable_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var canvas: Control = Control.new()
	canvas.size = Vector2(viewport.size)
	canvas.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	canvas.draw.connect(func() -> void:
		canvas.draw_texture_rect(_paper, Rect2(Vector2.ZERO, canvas.size), true)
		painter.call(canvas))
	viewport.add_child(canvas)
	add_child(viewport)
	for frame: int in range(2):
		await RenderingServer.frame_post_draw
	var image: Image = viewport.get_texture().get_image()
	viewport.queue_free()
	if image == null or image.is_empty():
		return null
	image.convert(Image.FORMAT_RGB8)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## The inside of the leaflet: the rules, one column per page, and a faint crease.
func _paint_inside(canvas: Control) -> void:
	var font: Font = ThemeDB.fallback_font
	var page: Vector2 = Vector2(PRINT_PAGE_PX)
	var margin: float = PRINT_MARGIN * _rules_font_px
	for index: int in range(2):
		canvas.draw_multiline_string(font, Vector2(page.x * index + margin, margin + font.get_ascent(_rules_font_px)),
				_rules_columns[index], HORIZONTAL_ALIGNMENT_LEFT, page.x - 2.0 * margin, _rules_font_px, -1, INK)
	canvas.draw_line(Vector2(page.x, 0.0), Vector2(page.x, page.y), Color(0.0, 0.0, 0.0, 0.07), 2.0)


## The outside of the leaflet: the back (left) plain, the cover (right) with the title.
func _paint_outside(canvas: Control) -> void:
	var font: Font = ThemeDB.fallback_font
	var page: Vector2 = Vector2(PRINT_PAGE_PX)
	var ink: Color = edition.card_color if edition != null else INK
	canvas.draw_string(font, Vector2(page.x, page.y * 0.42), CardDeck.GAME_NAME.to_upper(), HORIZONTAL_ALIGNMENT_CENTER, page.x, 200, ink)
	canvas.draw_rect(Rect2(page.x * 1.3, page.y * 0.475, page.x * 0.4, 5.0), ink)
	canvas.draw_string(font, Vector2(page.x, page.y * 0.57), "pravidla", HORIZONTAL_ALIGNMENT_CENTER, page.x, 80, INK)


## How far the leaflet is open (0 folded, 1 open before the eyes): both pages turn on the fold.
func _set_sheet_open(amount: float) -> void:
	_read_open = amount
	var eased: float = smoothstep(0.0, 1.0, amount)
	_sheet_base.rotation = Vector3(0.0, 0.0, READ_PAGE_TILT * eased)
	_sheet_cover.rotation = Vector3(0.0, 0.0, lerpf(SHEET_SPRING, PI - READ_PAGE_TILT, eased))
	for index: int in range(_sheet_looks.size()):
		# The cover lies turned over: its free edge curls towards its down side.
		_sheet_looks[index].set_shader_parameter("bow", READ_BOW * eased * (1.0 if index < 2 else -1.0))
		_sheet_looks[index].set_shader_parameter("fold_shade", READ_FOLD_SHADE * eased)


## How the leaflet is lit: 0 as on the table under the lamp, 1 before the eyes.
func _set_read_light(amount: float) -> void:
	_read_light = amount
	for look: ShaderMaterial in _sheet_looks:
		look.set_shader_parameter("tint", PAPER_DIM.lerp(READ_TINT, amount))
		look.set_shader_parameter("glow", READ_GLOW * amount)


## Where the open rules are read: square before the eyes, the fold in the middle of the view, as near
## as lets the nearest edges (the pages lean and curl towards the eyes) fill READ_FILL of the view.
func _read_pose() -> Transform3D:
	var reach: float = tan(deg_to_rad(_view_fov) * 0.5) * READ_FILL
	var view_size: Vector2 = get_viewport().get_visible_rect().size
	var aspect: float = view_size.x / maxf(view_size.y, 1.0)
	var nearest: float = maxf(SHEET_SIZE.y * 0.5 / reach, SHEET_SIZE.x * cos(READ_PAGE_TILT) / (reach * aspect))
	var depth: float = nearest + SHEET_SIZE.x * sin(READ_PAGE_TILT) + READ_BOW
	var right: Vector3 = _view.basis.x.normalized()
	var toward_eyes: Vector3 = _view.basis.z.normalized()
	var turn: Basis = Basis(right, toward_eyes, right.cross(toward_eyes))
	return Transform3D(turn, _view.origin - toward_eyes * depth + right * (SHEET_SIZE.x * 0.5))


## True while the rules are taken up before the eyes (on their way, open or going back).
func rules_shown() -> bool:
	return _read_state != 0


## Font size of the printed rules, in pixels of a printed page (PRINT_PAGE_PX).
func rules_font_px() -> int:
	return _rules_font_px


## Takes the rules up before the local player's eyes, then opens them.
func _read_rules() -> void:
	if _read_state != 0 or _sheet == null:
		return
	_read_state = 1
	_stop_flight(_sheet)
	var from: Transform3D = _sheet.global_transform
	var tween: Tween = create_tween()
	_sheet.set_meta(&"tween", tween)
	tween.tween_method(func(amount: float) -> void:
		_sheet.global_transform = _between(from, _read_pose(), amount, 0.0)
		_set_read_light(amount), 0.0, 1.0, READ_LIFT_SEC)
	tween.tween_method(_set_sheet_open, 0.0, 1.0, READ_OPEN_SEC)


## Folds the rules and puts them back at their place on the table; `at_once`: there at once.
func close_rules(at_once: bool = false) -> void:
	if _read_state == 0 or (_read_state == 2 and not at_once) or _sheet == null:
		return
	_stop_flight(_sheet)
	if at_once:
		_read_state = 0
		_set_sheet_open(0.0)
		_set_read_light(0.0)
		_sheet.global_transform = _sheet_home()
		return
	_read_state = 2
	var tween: Tween = create_tween()
	_sheet.set_meta(&"tween", tween)
	tween.tween_method(_set_sheet_open, _read_open, 0.0, READ_OPEN_SEC * _read_open)
	var start: Array = [_sheet.global_transform, _read_light]      # lambdas copy plain locals
	tween.tween_callback(func() -> void:
		start[0] = _sheet.global_transform
		start[1] = _read_light)
	tween.tween_method(func(amount: float) -> void:
		_sheet.global_transform = _between(start[0], _sheet_home(), amount, 0.0)
		_set_read_light(float(start[1]) * (1.0 - amount)), 0.0, 1.0, READ_LIFT_SEC)
	tween.tween_callback(func() -> void: _read_state = 0)


## The score pad: a block of paper (fine lines between the sheets on its sides), the top sheet with
## its printed lines (`_update_pad`) and a binding strip at the far end.
func _build_pad() -> void:
	_pad = Node3D.new()
	_pad.name = "ScorePad"
	add_child(_pad)
	var block_height: float = PAD_THICKNESS - 0.0004
	var block: MeshInstance3D = _make_box(Vector3(PAD_SIZE.x - 0.0008, block_height, PAD_SIZE.y - 0.0008), PAPER_DIM, 0.9, _pad,
			Vector3(0.0, block_height * 0.5, 0.0))
	var edges: StandardMaterial3D = block.material_override
	edges.albedo_texture = _sheet_edges()
	edges.uv1_triplanar = true
	edges.uv1_scale = Vector3(1.0, 1.0 / PAD_EDGE_TILE, 1.0)
	var sheet: PlaneMesh = PlaneMesh.new()
	sheet.size = PAD_SIZE
	var top: MeshInstance3D = _make_piece(sheet, PAPER_DIM, 0.9, _pad, Vector3(0.0, PAD_THICKNESS, 0.0))
	var paper: StandardMaterial3D = top.material_override
	paper.albedo_texture = _paper
	paper.uv1_scale = Vector3(PAD_SIZE.x / PAPER_TILE, PAD_SIZE.y / PAPER_TILE, 1.0)
	paper.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_make_box(Vector3(PAD_SIZE.x, PAD_THICKNESS + 0.001, 0.016), edition.card_color, 0.7, _pad,
			Vector3(0.0, (PAD_THICKNESS + 0.001) * 0.5, -PAD_SIZE.y * 0.5 + 0.008))
	_pad_print = Node3D.new()
	_pad.add_child(_pad_print)
	_pad_labels = Node3D.new()
	_pad.add_child(_pad_labels)


## The side of a block of paper sheets: a fine darker line between two sheets, tiling up the side.
static func _sheet_edges() -> Texture2D:
	var image: Image = Image.create(2, 8, false, Image.FORMAT_RGB8)
	for row: int in range(8):
		var shade: float = 0.8 if row % 4 == 3 else 1.0
		for column: int in range(2):
			image.set_pixel(column, row, Color(PAPER_PLAIN.r * shade, PAPER_PLAIN.g * shade, PAPER_PLAIN.b * shade))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## A short yellow pencil. It lies along the node's -Z with the tip at the far end; the node's origin
## is the middle of the pencil, on its axis.
func _build_pencil() -> void:
	_pencil = Node3D.new()
	_pencil.name = "Pencil"
	add_child(_pencil)
	var body: CylinderMesh = CylinderMesh.new()
	body.top_radius = PENCIL_RADIUS
	body.bottom_radius = PENCIL_RADIUS
	body.height = 0.130
	body.radial_segments = 6
	body.rings = 1
	var wood: CylinderMesh = CylinderMesh.new()
	wood.top_radius = 0.0
	wood.bottom_radius = PENCIL_RADIUS
	wood.height = 0.014
	wood.radial_segments = 6
	wood.rings = 1
	var lead: CylinderMesh = CylinderMesh.new()
	lead.top_radius = 0.0
	lead.bottom_radius = 0.0015
	lead.height = 0.004
	lead.radial_segments = 6
	lead.rings = 1
	# From the back end at +PENCIL_HALF along -Z: the body, the sharpened wood, the lead over the
	# wood's last 4 mm (both end in the same tip).
	var pieces: Array[Array] = [
		[body, Color(0.80, 0.60, 0.16), PENCIL_HALF - 0.065],
		[wood, Color(0.74, 0.60, 0.42), PENCIL_HALF - 0.130 - 0.007],
		[lead, INK, -PENCIL_HALF + 0.002],
	]
	for piece: Array in pieces:
		var made: MeshInstance3D = _make_piece(piece[0], piece[1], 0.6, _pencil, Vector3(0.0, 0.0, float(piece[2])))
		made.rotation = Vector3(-PI * 0.5, 0.0, 0.0)     # the mesh's +Y (the cone's point) to -Z


func _text(parent: Node3D, text: String, at: Vector3, font_size: int, color: Color) -> Label3D:
	var label: Label3D = Label3D.new()
	label.text = text
	label.font_size = font_size
	label.pixel_size = TEXT_PIXEL
	label.modulate = color
	label.outline_size = 0
	label.shaded = false
	label.double_sided = false
	label.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	label.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
	label.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	parent.add_child(label)
	label.position = at
	return label


## Writes names, the last rounds and the totals on the pad in pencil, between its printed lines.
func _update_pad() -> void:
	for holder: Node3D in [_pad_labels, _pad_print]:
		for child: Node in holder.get_children():
			child.queue_free()
	if rules == null:
		return
	var count: int = _seats.size()
	var column_step: float = (PAD_SIZE.x - 0.020) / float(count)
	var room: float = column_step - 0.004
	var y: float = PAD_THICKNESS + 0.0006
	var rows: Array[PackedInt32Array] = rules.history.slice(maxi(rules.history.size() - 5, 0))
	for seat: int in range(count):
		var x: float = (float(seat) - float(count - 1) * 0.5) * column_step
		var won: bool = rules.winners.has(seat)
		var name_text: String = seat_name(seat).left(8)
		_text(_pad_labels, name_text, Vector3(x, y, -0.072), _fit_font(name_text, room, 24), WINNER if won else PENCIL)
		for row: int in range(rows.size()):
			_text(_pad_labels, str(rows[row][seat]), Vector3(x, y, -0.046 + float(row) * 0.020), _fit_font(str(rows[row][seat]), room, 36), PENCIL)
		var total: String = str(rules.totals[seat])
		_text(_pad_labels, total, Vector3(x, y, 0.078), _fit_font(total, room, 46), WINNER if won else PENCIL)
		if _dropped.has(seat):
			_text(_pad_labels, "ze 100", Vector3(x, y, 0.048), _fit_font("ze 100", room, 28), WINNER)
	# Printed on the sheet: a line under the names, one over the totals, one between two columns.
	var print_y: float = PAD_THICKNESS + 0.0002
	for line_z: float in [-0.059, 0.061]:
		_make_box(Vector3(PAD_SIZE.x - 0.012, 0.0002, 0.0010), PAD_PRINT, 0.9, _pad_print, Vector3(0.0, print_y, line_z))
	for gap: int in range(1, count):
		_make_box(Vector3(0.0008, 0.0002, 0.172), PAD_PRINT, 0.9, _pad_print, Vector3((float(gap) - float(count) * 0.5) * column_step, print_y, 0.006))


## The biggest font size up to `largest` at which `text` is at most `width` metres wide on the table.
static func _fit_font(text: String, width: float, largest: int) -> int:
	var font: Font = ThemeDB.fallback_font
	var font_px: int = largest
	while font_px > 10 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px).x * TEXT_PIXEL > width:
		font_px -= 1
	return font_px
