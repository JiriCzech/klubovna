extends Control
## The clubhouse as a place to walk around in: the room, the loose props, one local player.
##
##   godot --path godot res://scenes/game/clubhouse.tscn
##   ... -- --autotest=<dir>   plays through walking, carrying, the stove, the vase, the curtains,
##                             sitting and a whole card game from code, saves screenshots, prints
##                             GAME_OK / GAME_FAIL
##   ... -- --shots=<dir>      saves the pause menu, the settings sheet and the fps counter as the
##                             player sees them, prints MENU_SHOTS_OK
##   ... -- --side-test=res://tests/<name>_side.gd --side-out=<dir> a small test in a file of its own, prints
##                             SIDE_OK / SIDE_FAIL
##   ... -- --phone-test=<dir> only the phone part of the autotest (also in --autotest), prints
##                             PHONE_OK / PHONE_FAIL
##   ... -- --arrival-test=<dir> only the start of the evening: the friends come in and sit (also
##                             step 0 of --autotest), prints ARRIVAL_OK / ARRIVAL_FAIL
##   ... -- --devices-test=<dir> the room's switches, sockets and drawers and a record played on the
##                             gramophone through its pointer, prints DEVICES_OK / DEVICES_FAIL
##
## Who decides what:
## - `ClubhouseState` holds the world state and the rules (the authority).
## - This scene turns the local player's keys and mouse into intents, and shows what the state says.
## - `PlayerController` and `PropBody` are bodies; they follow.
## - `CardGameRules` is the authority of the card game; `CardTable` shows it and lets the seats play.
##
## The 3D world renders into a SubViewport, so the test always renders 1920 x 1080.

## A network game (`multiplayer_contract.md`): the host tells the others what happened, a joined player's computer
## tells the host what its player wants. In a solo game nobody listens.
signal net_out(what: StringName, args: Array, except: int)
## A friend noticed something in the room (`room_event`).
signal room_event_noticed(event: String, friend: int)

const TEST_SIZE: Vector2i = Vector2i(1920, 1080)
const LOCAL_PARTICIPANT: int = 1
## What a player's pose carries besides the place and the look (bits).
const POSE_TORCH: int = 1
const POSE_THIRD_PERSON: int = 2
const POSE_LOOKS_OUT: int = 4
const POSE_PHONE: int = 8
const POSE_AIMS: int = 16
const OBJECTIVE_TOGETHER: String = "Posaďte se všichni ke stolu"
const NOT_ALL_SEATED_NOTICE: String = "Ještě nesedí všichni."
const STATION_BUSY: String = "Obsazeno"
## Where the second to fourth player stand at the start, from the first one: metres to the right and ahead.
const START_STEPS: Array[Vector2] = [Vector2(0.8, 0.0), Vector2(-0.8, 0.0), Vector2(0.35, 0.95)]
## What aiming at the arcade offers.
const ARCADE_PLAY: String = "Hrát Vesmírnou hlídku"
const LOOK_SPEED: float = 0.0024
const THROW_SPEED: float = 6.5
## The left button held this long with a thing in the hand throws it when let go; a shorter press puts it down.
## Wound up, the hand draws the thing back by THROW_DRAW (right, up, towards the body).
const THROW_HOLD_SEC: float = 0.35
const THROW_DRAW: Vector3 = Vector3(0.10, 0.12, 0.22)
const THROW_READY_PROMPT: String = "[Pusť LTM] Hodit    [PTM] Nechat v ruce"
## A kettle or a mug set down on foot: the room it needs (radius, height), and how far round the spot a free one is
## looked for (steps of a ring, eight a ring). A kettle put down this near to the hot plate stands on it.
const STAND_ROOM: Dictionary[String, Vector2] = {"kettle": Vector2(0.098, 0.15), "mug": Vector2(0.045, 0.085)}
## Places for a mug or the kettle on the card table (play test with Eda, F10a: a mug stood in the cards): this far
## from the table's middle, at these angles from a seat's axis. The rows of cards reach 0.51 m out and 0.30 m to each
## side of a seat's axis, so every place is clear of them; the kettle is wider and takes only the diagonals.
const TABLE_VESSEL_RING: float = 0.63
const TABLE_VESSEL_ANGLES: PackedFloat32Array = [45.0, 25.0, 65.0]
const TABLE_TOP_NEAR: float = 0.06
## A seated player's reach for their mug on the table, from the seat.
const TABLE_SIP_REACH: float = 1.1
## Handing a mug of tea to a friend at the table (solo): how near the player stands and how exactly they look at the
## friend, the friend's wait before the first sip and between the next ones (seconds, from .. to).
const SERVE_REACH: float = 2.6
const SERVE_AIM_DEG: float = 16.0
const SERVE_FIRST_SIP_SEC: float = 0.9
const SERVE_NEXT_SIP_SEC: Vector2 = Vector2(14.0, 24.0)
const SERVE_TEXT: String = "Podat čaj: %s"
## Music at the knob's top step this long gets a word from a friend (and again by the event's cooldown).
const LOUD_MUSIC_AFTER_SEC: float = 5.0
## For that sip the mug comes this far below the eyes and this far before the face.
const TABLE_SIP_BELOW_EYE: float = 0.15
const TABLE_SIP_BEFORE_MOUTH: float = 0.17
const STAND_TRIES: int = 16
const STAND_STEP: float = 0.09
const KETTLE_NEAR_PLATE: float = 0.22
const COLD_STOVE: float = 0.05                # less heat than this does not warm the kettle
const CURTAIN_SEC: float = 0.9
## Id of the front window's curtain zone (the east window's has none).
const FRONT_CURTAINS_ID: String = "front"
const HINT_SEC: float = 12.0
const VERB_INTERACT: StringName = &"interact"
const VERB_PRIMARY: StringName = &"primary"
const VERB_SECONDARY: StringName = &"secondary"
## The crosshair dot (pixels): at rest, how much a full bloom adds, while aiming, what a hit adds, and a hit's colour.
const CROSSHAIR_SIZE: float = 6.0
const CROSSHAIR_BLOOM: float = 12.0
const CROSSHAIR_AIMED: float = 4.0
const CROSSHAIR_HIT: float = 6.0
const CROSSHAIR_HIT_HEAD: float = 12.0
const CROSSHAIR_HIT_COLOR: Color = Color(1.0, 0.25, 0.2)
const VERB_FOCUS: StringName = &"focus"
const VERB_INFO: StringName = &"info"
const VERB_KEYS: Dictionary[StringName, String] = {VERB_INTERACT: "E", VERB_PRIMARY: "LTM", VERB_SECONDARY: "PTM", VERB_FOCUS: "F"}
const CARD_BOX_ID: String = "card_game"
## The card box on the floor under or beside the table cannot be taken (the table top and the chairs are in the way
## of the reach, and nobody crouches): this far under the table top, within this far of the table's middle. After
## `BOX_LOST_SAY_SEC` at rest there a friend says so, after `BOX_LOST_RETURN_SEC` the box is back on the table.
## The light dies while the player sits at the cards: after this beat the player's character gets up by itself, as the
## friends do, so the first thing to do in the dark is to walk, not to look for the key that stands up.
const BLACKOUT_STAND_SEC: float = 0.9
const BOX_LOST_UNDER: float = 0.25
const BOX_LOST_REACH: float = 1.5
const BOX_LOST_FELL_OUT: float = 1.5
const BOX_LOST_SAY_SEC: float = 2.0
const BOX_LOST_RETURN_SEC: float = 4.5
const BOX_LOST_NOTICE: String = "Karty jsou zpátky na stole"
const BOARD_TORN_NOTICE: String = "Prkno spadlo. Zatluč oba hřebíky hned po sobě."
## The lights the room starts without in `EveningStart.Mode.ARRIVAL` (the arcade's screen glows on its own).
const DARK_START_LIGHTS: PackedStringArray = ["pendant", "fairy", "floor_lamp", "neon"]
## The room's own sound (made by `tools/build_arrival_audio.py`): the neon's hum, which plays while the neon gives
## light. Its level is the one the title scene's arrival ends on (`MenuAudio`, which a test compares), so the change
## of scene has no step in the sound. No room tone: the room is silent until the stove burns (the user, 2026-12-10).
const NEON_HUM: AudioStream = preload("res://assets/sounds/arrival/neon_hum_loop.ogg")
const NEON_HUM_DB: float = 0.0
const NEON_HUM_UNIT_SIZE: float = 2.5
const NEON_HUM_MIN_LEVEL: float = 0.05
## In the room the hum is a faint sound that is heard only close to the sign: `NEON_HUM_NEAR_DB` under the arrival's
## level, and gone at `NEON_HUM_MAX_DISTANCE` m (Godot fades a 3D sound linearly to nothing there). The table in the
## middle of the room is farther from the neon than that.
const NEON_HUM_NEAR_DB: float = -8.0
const NEON_HUM_MAX_DISTANCE: float = 3.0
## The friends of the evening are data: `FriendSheets` (data/social/friends.json) says who they are, the seat each
## likes and the seed of their looks, in the order they come in (the phone's roles a, b, c).
const FRIEND_STANDS: Array[Vector3] = [Vector3(-1.35, 0.0, 0.35), Vector3(0.25, 0.0, -1.35), Vector3(1.35, 0.0, 0.4)]
const FRIEND_OUTFIT_SEED: int = 7
## The friends stay young adults (`plan_engine_postav.md`, E7): the generator draws their age from this list only.
const FRIEND_AGES: Array[int] = [CharacterAge.DEFAULT_AGE]
const DEAL_REPEAT_SEC: float = 0.11
const ZOOM_STEP: float = 0.25           # focus mode: one notch of the mouse wheel (the whole zoom is 0..1)
const ZOOM_SPEED: float = 10.0          # how fast the view follows the wheel
const PROMPT_BOTTOM: float = -150.0
const PROMPT_BOTTOM_FOCUS: float = -34.0
## The card game ends sooner in the autotest.
const TEST_END_SCORE: int = 30
## The autotest grows the local card row to this many cards (the longest row the table is laid out for).
const LONG_ROW: int = 8
const VERY_LONG_ROW: int = 14         # a round of its own grows the local row this long (A2-F3)
const SOUND_MIX_FLOOR_DB: float = -30.0   # the loudest moment after the first call must reach the mix above this
## Autotest: one rank of each kind of power (KUK, ŠPEH, VÝMĚNA).
const POWER_TEST_RANKS: Array[int] = [8, 10, 12]
const RELEASE_DROP: StringName = &"drop"
const SHARD_MASS: float = 0.05
## How loud a mug breaks, and the kettle's clang from the softest knock that counts to a hard throw (dB).
const MUG_BREAK_DB: float = 2.0
const KETTLE_CLANG_DB: Vector2 = Vector2(-10.0, 2.0)
## The turn of the evening (`NightTurn`): it comes this long into the third card round; from the menu's "Konec
## večera" this long after the start.
const THIRD_ROUND_TURN_SEC: float = 20.0
const TURN_START_SEC: float = 5.0
const NIGHT_LINE_SEC: float = 3.6
## The colour of a name that speaks from outside the house.
const OUTSIDE_LINE_COLOR: Color = Color(0.62, 0.78, 1.0)
## Boards nailed over each window, and how many lean by the stove (as many as both windows take).
const BOARDS_ON: Dictionary[String, int] = {"front_window": 4, "window": 3}
const LEANING_BOARDS: int = 7
## The east window's boards start above the flower pot on its sill.
const BOARDS_CLEAR: Dictionary[String, float] = {"window": 0.30}
## What the player thinks of grandpa's crate before the night turns.
const CRATE_NOTE: String = "Dědova bedna. Teď ji nepotřebuju."
const MUM_THREAD: String = "mama"
## The hand torch (key L, once the mains are gone).
const TORCH_ENERGY: float = 2.6
const TORCH_RANGE: float = 9.0
const TORCH_ANGLE: float = 24.0
const TORCH_COLOR: Color = Color(1.0, 0.95, 0.84)
const TORCH_SOUND: AudioStream = preload("res://assets/sounds/finale/torch_click.wav")
const VASE_BREAK_SOUND: AudioStream = preload("res://assets/sounds/night/glass_break.wav")
const VASE_BREAK_CRISP: AudioStream = preload("res://assets/sounds/fight/hit_glass.ogg")
const KEY_CLINK_SOUND: AudioStream = preload("res://assets/sounds/fight/casing_wood.ogg")
const KEY_PICKUP_SOUND: AudioStream = preload("res://assets/sounds/arrival/gate_latch.ogg")
const NOTICE_SEC: float = 4.0            # how long a notice (a refused Tab, a new message) stays in the prompt
const PHONE_ROLES: PackedStringArray = ["a", "b", "c"]     # the friends in the phone's messages, by seat order
const PHONE_FALLBACK_NAMES: PackedStringArray = ["Alex", "Sam", "Robin"]
const PHONE_TEST_DIR: String = "user://autotest_phone"    # the test's own photos and scores
const STATION_TEST_DIR: String = "user://autotest_station"  # the test's own arcade scores
const STATION_MARGIN: float = 0.06                          # zones of the arcade and the PC reach this far past them
## Quick reactions to a friend at the card table: key -> reaction (`TableTalk.REACTIONS`).
const REACTION_KEYS: Dictionary[int, StringName] = {KEY_1: &"squint", KEY_2: &"laugh", KEY_3: &"praise", KEY_4: &"tease"}
## The friends' colours in subtitles, by their order in the sheets (`FriendSheets`).
const FRIEND_COLORS: Array[Color] = [Color(1.0, 0.78, 0.40), Color(0.56, 0.85, 1.0), Color(0.76, 0.95, 0.52)]
const SUBTITLE_ABOVE_PROMPT: float = 40.0     # px from the prompt's bottom edge up to the subtitle's
const REACTIONS_ABOVE_PROMPT: float = 38.0    # ... to the plate with the reaction keys (the subtitle then goes above it)
const REACTIONS_PLATE_HEIGHT: float = 50.0    # the plate and a little air: the subtitle stands this far above its bottom
const REACTIONS_FONT: int = 20
const REACTIONS_WAIT_ALPHA: float = 0.4       # the plate while the last reaction still holds the next one back
const PROMPT_LINE: float = 28.0               # every further line of the prompt pushes them up this much
const FACE_ANSWER_SEC: float = 2.4            # a friend's face while it answers a reaction
## The start of the evening (G3 slice B, `EveningPlan`): the autotest lets everything come this many times sooner.
## At 4 the knocks come 6.25 s apart, longer than one door cycle: each friend gets the door opened and shut.
const EVENING_TEST_SPEED: float = 4.0
const KNOCK_TO_OPEN_SEC: float = 1.6          # from the knock until the door starts to open
const DOOR_SWING_SEC: float = 0.7             # the leaf swings open or shut in this time
const GATE_SWING_SEC: float = 0.75            # the fence gate swings open or shut in this time
## The mist seen from inside begins this far behind the farthest wall in the view (m).
const FOG_BEHIND_WALL: float = 0.4
const FOG_VIEW_POINTS: Array[Vector2] = [Vector2(0.5, 0.5), Vector2(0.0, 0.5), Vector2(1.0, 0.5), Vector2(0.0, 0.25), Vector2(1.0, 0.25),
		Vector2(0.0, 0.75), Vector2(1.0, 0.75)]
const DARK_EYES_SEC: float = 3.0              # so long until the eyes are used to the dark
## A sip: the mug goes up, the tea goes down, the mug goes back (seconds), and how far it leans, full and nearly empty.
const SIP_TASTE: PackedStringArray = ["Horká voda.", "Slabý čaj.", "Akorát.", "Hořký jak pelyněk."]
const SIP_TASTE_COLD: PackedStringArray = ["Studená voda.", "Slabý a studený.", "Dobrý, jen vystydl.", "Hořký a studený."]
const SIP_UP_SEC: float = 0.45
const SIP_DRINK_SEC: float = 0.95
const SIP_DOWN_SEC: float = 0.50
const SIP_LEAN: Vector2 = Vector2(0.50, 1.15)
const FOG_BLEND_SPEED: float = 12.0           # smoothly blends fog between indoor and outdoor depth
const OUTSIDE_LIGHT_SPEED: float = 1.5        # ... and the light on people and things between the room's and the yard's (per second)
const ENTER_AT_OPEN: float = 0.75             # a friend steps in once the door is this far open
const DOOR_CLEAR_MARGIN: float = 0.45         # the door shuts once the friend is this far past the leaf's reach
const DOOR_SHUT_LATEST_SEC: float = 6.0       # ... or this long after the friend stepped in
const GREETING_SEC: float = 3.2               # a greeting stays this long as a subtitle
const INTRO_AFTER_GREETING_SEC: float = 0.4   # then the friend says their name (`_introduce`)
const ALL_SEATED_DELAY_SEC: float = 1.2       # after the last friend sits, somebody says so
const RALLY_STEP_SEC: float = 0.8             # called to the table, the friends set off this far apart
const OUTSIDE: Vector3 = Vector3(0.0, -20.0, 0.0)    # where friends wait before they come (out of sight)
const NOT_SEATED_NOTICE: String = "Kamarádi ještě nesedí u stolu."
const AIM_PROMPT: String = "[LTM] Vyfotit    [Kolečko] Přiblížit    [PTM] Zpět    [Tab] Schovat mobil"
const DOOR_SOUNDS: Dictionary[StringName, AudioStream] = {
	&"door_knock": preload("res://assets/sounds/door_knock.wav"),
	&"door_open": preload("res://assets/sounds/door_open.wav"),
	&"door_close": preload("res://assets/sounds/door_close.wav"),
	&"lock": preload("res://assets/sounds/arrival/key_unlock.ogg"),
}

var _container: SubViewportContainer = null
var _world: SubViewport = null
var _room: ClubhouseRoom = null
var _state: ClubhouseState = null
var _player: PlayerController = null
var _participants: Dictionary[int, PlayerController] = {}
var _props: Dictionary[String, PropBody] = {}
var _prop_holder: Node3D = null
var _shards: Array[RigidBody3D] = []
var _mug_shards: Dictionary[int, Array] = {}                 # mug number -> the meshes of its pieces (`MugShards`), loaded at the first break
var kettle_clangs: int = 0                                   # how often the kettle clanged (the tests read it)
var _curtain_amount: float = 0.0
var _front_curtain_amount: float = 0.0
var _card_table: CardTable = null
var _card_rules: CardGameRules = null
var _cards_host: CardRulesHost = null        # network game, host: tells every player what they may know of the cards
var _repeat_left: float = 0.0
var _focus_dir: Vector3 = Vector3.BACK                  # focus mode: from the table centre to the own seat
var _zoom: float = 0.0                                  # focus mode: how far the view is zoomed in right now (0..1)
var _zoom_aim: Vector3 = Vector3.ZERO                   # ... and where it is aimed (see `CardTable.zoom_view`)
var _zoom_goal: float = 0.0                             # where the mouse wheel has set the zoom
var _zoom_aim_goal: Vector3 = Vector3.ZERO
var _pick_misses: int = 0
var _outline_misses: int = 0        # the hover outline was not on the thing the pointer is on (`_check_outline`)
var _outline_checks: int = 0
## Autotest only: lets real input events through and counts the mouse events that arrive.
var _probe_input: bool = false
var _probe_events: int = 0
var _quality: QualitySettings.Preset = QualitySettings.DEFAULT_PRESET

var _crosshair: Control = null
var _hit_marker: HitMarker = null
var _prompt: Label = null
var _hint: Label = null
var _menu: Control = null
var _menu_panel: PanelContainer = null
var _settings: SettingsPanel = null
var _resume_button: Button = null
var _hint_left: float = HINT_SEC
var _autotest_dir: String = ""
var _test_real_seat: bool = false    # a side test plays with the player's own way of sitting down
var _side_test: String = ""           # --side-test=<res path> with --side-out=<dir>: a test in a file of its own
var _phone_only: bool = false        # --phone-test: only the phone part of the autotest
var _arrival_only: bool = false      # --arrival-test: only the start of the evening
var _phone: PhoneCarry = null
var _notice: String = ""
var _notice_left: float = 0.0
var _talk: TableTalk = null                  # the friends' moods and lines while a card game is out
var _talk_participants: PackedInt32Array = PackedInt32Array() # card seat -> participant
var _room_reactions: RoomReactions = null    # what the friends notice in the room (solo; `room_event`)
var _reaction_faces: Dictionary[int, float] = {}             # friend -> seconds until the face of a reaction relaxes
var _climate: RoomClimate = null             # how warm the room is (solo: the friends feel it and say so)
var _climate_check: float = 0.0              # seconds to the next look at the climate
var _loud_for: float = 0.0                   # seconds the music has played with the volume knob at its top
var _talk_names: PackedStringArray = PackedStringArray()     # card seat -> name
var _talk_colors: Array[Color] = []                          # card seat -> colour of the name
var _subtitle: HBoxContainer = null          # "Name: line", the name in the friend's colour
var _reactions: HBoxContainer = null         # "Name  [1] Přimhouřit oči  …" while a reaction is possible
var _reactions_plate: PanelContainer = null  # the dark plate the row stands on
var _talk_hud_seats: Vector2i = Vector2i(-1, -1)    # the seats the two rows show (x subtitle, y reactions)
var _subtitle_who: String = ""               # the name the subtitle shows (its colour is set when it changes)
var _menu_shots: bool = false                # --shots: the menu pictures (the friends sit from the start)
var _evening: EveningPlan = null             # G3 slice B: messages, knocks, greetings, the objective line
var _friend_order: Array[int] = []           # the friends' participants in the order they come in
var _friend_sheets: FriendSheets = null      # who the friends are (data/social/friends.json); solo only
var _friend_sheet: Dictionary[int, int] = {}     # friend's participant -> index of their sheet
var _friend_tags: Dictionary[int, NameTag] = {}  # friend's participant -> the name over their head
var _introduced: Dictionary[int, bool] = {}      # friends who have said their name (the tag shows from then on)
var _intro_due: Dictionary[int, float] = {}      # friend who came in -> seconds until they say their name
var _seat_wish: Dictionary[int, String] = {}     # participant -> the seat it likes
var _seat_goal: Dictionary[int, String] = {}     # participant -> the seat it walks to
var _outside: Array[int] = []                # friends who have not come in yet
var _entries: Array[Dictionary] = []         # {participant, phase, left}: knocked, waiting at the door, walking in
const FRIEND_HANGOUT_SPOTS: Array[Dictionary] = [
	{"pos": Vector3(1.85, 0.0, 2.15), "look": Vector3(2.98, 0.70, 3.28)},     # stove warmth
	{"pos": Vector3(2.25, 0.0, -2.50), "look": Vector3(3.42, 1.35, -3.80)},   # arcade cabinet
	{"pos": Vector3(-0.35, 0.0, -2.55), "look": Vector3(0.0, 1.20, -4.00)},   # games shelf
	{"pos": Vector3(-2.15, 0.0, 0.95), "look": Vector3(-3.60, 0.95, 1.15)},   # gramophone chest
	{"pos": Vector3(0.45, 0.0, 2.95), "look": Vector3(0.45, 1.50, 4.50)},     # front window
	{"pos": Vector3(-2.25, 0.0, -2.65), "look": Vector3(-3.60, 1.10, -3.42)}, # tea counter
]
const FRIEND_CRISIS_SPOTS: Dictionary[int, Array] = {
	NightTurn.Stage.DARK: [
		{"pos": Vector3(0.45, 0.0, 2.95), "look": Vector3(0.45, 1.45, 6.0)},
		{"pos": Vector3(-1.45, 0.0, 2.40), "look": Vector3(-2.0, 1.30, 4.2)},
		{"pos": Vector3(1.80, 0.0, 2.05), "look": Vector3(0.45, 1.45, 4.5)},
	],
	NightTurn.Stage.SEEN: [
		{"pos": Vector3(0.85, 0.0, 2.85), "look": Vector3(0.45, 1.45, 6.0)},
		{"pos": Vector3(-1.25, 0.0, 2.25), "look": Vector3(-2.0, 1.30, 4.2)},
		{"pos": Vector3(1.85, 0.0, 1.85), "look": Vector3(0.45, 1.45, 5.0)},
	],
	NightTurn.Stage.BANGING: [
		{"pos": Vector3(-0.85, 0.0, 2.00), "look": Vector3(-2.0, 1.30, 4.2)},
		{"pos": Vector3(0.90, 0.0, 2.45), "look": Vector3(-2.0, 1.30, 4.2)},
		{"pos": Vector3(1.85, 0.0, 1.45), "look": Vector3(-2.0, 1.30, 4.2)},
	],
	NightTurn.Stage.BOARD_FRONT: [
		{"pos": Vector3(-0.95, 0.0, 1.95), "look": Vector3(0.45, 1.45, 4.2)},
		{"pos": Vector3(1.85, 0.0, 1.80), "look": Vector3(0.45, 1.45, 4.2)},
		{"pos": Vector3(-1.85, 0.0, 0.55), "look": Vector3(-2.0, 1.30, 4.2)},
	],
	NightTurn.Stage.BREAK: [
		{"pos": Vector3(-1.90, 0.0, -0.35), "look": Vector3(3.9, 1.50, -1.45)},
		{"pos": Vector3(-1.75, 0.0, 1.30), "look": Vector3(3.9, 1.50, -1.45)},
		{"pos": Vector3(-1.40, 0.0, -1.80), "look": Vector3(3.9, 1.50, -1.45)},
	],
	NightTurn.Stage.BOARD_EAST: [
		{"pos": Vector3(-2.00, 0.0, -0.55), "look": Vector3(3.9, 1.50, -1.45)},
		{"pos": Vector3(-1.70, 0.0, 1.45), "look": Vector3(3.9, 1.50, -1.45)},
		{"pos": Vector3(-1.35, 0.0, -2.05), "look": Vector3(3.9, 1.50, -1.45)},
	],
	NightTurn.Stage.SEALED: [
		{"pos": Vector3(0.35, 0.0, -2.35), "look": Vector3(1.82, 0.45, -3.9)},
		{"pos": Vector3(-0.85, 0.0, -2.20), "look": Vector3(1.82, 0.45, -3.9)},
		{"pos": Vector3(2.25, 0.0, -1.65), "look": Vector3(1.82, 0.45, -3.9)},
	],
	NightTurn.Stage.CRATE: [
		{"pos": Vector3(0.35, 0.0, -2.35), "look": Vector3(1.82, 0.45, -3.9)},
		{"pos": Vector3(-0.85, 0.0, -2.20), "look": Vector3(1.82, 0.45, -3.9)},
		{"pos": Vector3(2.30, 0.0, -1.55), "look": Vector3(1.82, 0.45, -3.9)},
	],
	NightTurn.Stage.GUNS: [
		{"pos": Vector3(0.45, 0.0, 2.75), "look": Vector3(0.45, 1.40, 8.0)},
		{"pos": Vector3(-0.65, 0.0, -2.15), "look": Vector3(1.82, 0.45, -3.9)},
		{"pos": Vector3(1.85, 0.0, 1.95), "look": Vector3(0.45, 1.40, 8.0)},
	],
	NightTurn.Stage.POLICE: [
		{"pos": Vector3(0.55, 0.0, 2.90), "look": Vector3(0.45, 1.40, 9.0)},
		{"pos": Vector3(-0.90, 0.0, 2.55), "look": Vector3(-2.0, 1.30, 7.0)},
		{"pos": Vector3(1.80, 0.0, 2.35), "look": Vector3(0.45, 1.40, 9.0)},
	],
	NightTurn.Stage.CALL: [
		{"pos": Vector3(-0.90, 0.0, 2.60), "look": Vector3(-2.0, 1.30, 5.5)},
		{"pos": Vector3(0.45, 0.0, 2.75), "look": Vector3(-2.0, 1.30, 5.5)},
		{"pos": Vector3(-1.85, 0.0, 1.65), "look": Vector3(-2.0, 1.30, 5.5)},
	],
}

var _walks: Dictionary[int, FriendWalk] = {} # friends on their way to a chair or indoor spot
## Of the walks that ended: seconds friends spent giving way, and the nearest two bodies came (tests read them).
var walk_gave_way: float = 0.0
var walk_nearest: float = INF
var friends_give_way: bool = true            # a test turns it off to see what the walks look like without it
var _rally_due: Dictionary[int, float] = {}  # friend -> seconds until it sets off for its chair (one after another)
var _friend_look: Dictionary[int, Vector3] = {}         # participant -> world point a standing friend faces
var _friend_hangout_left: Dictionary[int, float] = {}   # participant -> seconds before heading to table seat
var _friend_crisis_left: Dictionary[int, float] = {}    # participant -> seconds before shifting crisis lookout
var _friend_pending_move: Dictionary[int, Dictionary] = {} # participant -> {delay, pos, look} staggered reaction queue
var _friend_spot_idx: Dictionary[int, int] = {}         # participant -> last used hangout spot index
var _stretch_due: float = -1.0                          # delay before a friend stands up when the player leaves table
var _box_rallied: bool = false                          # true once Kabo box on table called browsing friends to sit
var _blackout_stand_left: float = -1.0                  # seconds until the seated player gets up after the light died
var _box_lost_for: float = 0.0                          # seconds the card box has lain where nobody can take it
var box_returns: int = 0                                # times the lost card box was put back on the table (tests)
var _life_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _night: NightTurn = null                 # the turn of the evening: message, blackout, window, figures, banging
var _yard: NightYard = null                  # the yard of that night (the arena, the figures, the sparks)
var _turn_due: float = -1.0                  # seconds until the turn starts by itself (-1 = not counting)
var _rounds_done: int = 0                    # card rounds scored to their end
var _mum_posted: bool = false                # Mum's message has come (a joined player's own message of the night)
var _night_thread: String = MUM_THREAD       # who wrote it
var _torch: SpotLight3D = null
var _torch_sound: AudioStreamPlayer = null
var _turn_only: bool = false                 # --turn-test
var _boards: Dictionary[String, NightBoards] = {}      # by window: "front_window", "window"
var _window: NightWindow = null              # the east window breaking in
var _night_zones: Dictionary[String, InteractZone] = {}   # "curtains:<window>", "board:<window>", "door"
var _boards_taken: int = 0                   # boards gone from the pile in front of grandpa's crate
var _crate: NightCrate = null                # grandpa's crate, null when the room has none
var _has_crate_key: bool = false             # brass key taken from inside the shattered ceramic vase
var _vase_key_body: RigidBody3D = null       # fallen brass key waiting among the vase shards
var _vase_key_zone: InteractZone = null      # [E] pickup zone attached to the fallen key
var _vase_sound_main: AudioStreamPlayer3D = null
var _vase_sound_crisp: AudioStreamPlayer3D = null
var _key_sound: AudioStreamPlayer3D = null
var _gun: NightGun = null                    # the pistol out of the crate
var _police: NightPolice = null              # the patrol car and the policeman
var _ammo: Label = null                      # the rounds, bottom right, with the gun in the hand
var _range: NightRange = null                # the shooting range compatibility wrapper
var _fight: NightFight = null                # owner of outdoor zombie combat (F2–F3)
var _fight_hud: NightFightHud = null         # arcade HUD + fear/end overlay (below pause menu)
var _grab_toggle_button: Button = null       # Esc menu toggle for gun tuning on the range
var _range_start: bool = false               # --range or EveningStart.Mode.RANGE
var _range_no_grab: bool = false             # --range-no-grab: gun tuning without grabs
var _range_only: bool = false                # --range-test
var _threat_only: bool = false               # --threat-test
var _threat_sabotage: bool = false           # --threat-sabotage
var _grab_only: bool = false                 # --grab-test
var _grab_sabotage: bool = false             # --grab-sabotage
var _evening_fight_only: bool = false        # --evening-fight-test
var _evening_fight_sabotage: bool = false    # --evening-fight-sabotage
var _range_crowd: int = 0                    # --range-crowd=N with --range-test: measure the frame rate with N up
var _test_hold: bool = false                 # a test holds E down
var _test_aim: bool = false                  # a test holds the right button down
var _police_only: bool = false               # --police-test
var _night_props_only: bool = false          # --night-props-test: the crate, the crowbar, the boards, the hammer
var _evening_line: Dictionary = {}           # {name, color, text, left}: a line said outside the card game
var _all_seated_left: float = -1.0           # counts down to the "everybody here" line
var _objectives_over: bool = false           # the objective line ends for good once the game is out
var _objective_hud: ObjectiveHud = null      # top-right task card with hint and completion animation
var _objective: Label = null                 # the first thing still to do, top right (title inside ObjectiveHud)
var _door_sound: AudioStreamPlayer3D = null
var _door_user_open: bool = false
var _door_zone_rest: Transform3D = Transform3D.IDENTITY
var _gate_user_open: bool = false
var _gate_amount: float = 0.0
var _gate_sound: AudioStreamPlayer3D = null
var _player_outside: bool = false
var _arcade: ArcadeMachine = null
var _pc: RetroPc = null
var _station: Node3D = null                  # the arcade, the PC or the gramophone while the player stands at it (station focus)
var _station_only: bool = false              # --station-test: only the arcade and the PC
var _controls: RoomControls = null           # the light switch, the sockets, the drawers and the gramophone
var _record_player: RecordPlayer = null
var _tea_view: TeaView = null
var _tea_station: TeaStation = null          # making tea at the kitchen worktop
var _drinks: Dictionary[int, float] = {}     # who drinks from the mug in their hand -> seconds since they began
var _table_sips: Dictionary[String, Dictionary] = {}    # mug on the table somebody drinks from -> {who, time, home, stay}
var _served: Dictionary[String, Dictionary] = {}        # mug handed to a friend -> {friend, wait, tasted, verdict, verdict_in}
var _throw_press: float = -1.0               # seconds the left button is down with a throwable thing in the hand; -1 = it is not
var _stove_station: StoveStation = null      # lighting and feeding the stove by hand
var _stove_audio: StoveAudio = null
var _devices_only: bool = false              # --devices-test: only the room's controls and the gramophone
var _neon_hum: AudioStreamPlayer3D = null
var _start_mode: EveningStart.Mode = EveningStart.Mode.DEFAULT     # how this evening starts (`EveningStart`)
## The local player's participant: 1 in a solo game and for whoever created a network game.
var _me: int = LOCAL_PARTICIPANT
var _net: NetGame = null                     # only in a network game
## True on a joined player's computer: the host decides, this scene shows it.
var mirror: bool = false
var _net_props: NetProps = null
var _pose_flags: Dictionary[int, int] = {}   # other player -> what their last pose said (POSE_*)
var _torches: Dictionary[int, SpotLight3D] = {}        # other player -> their torch
var _name_tags: Dictionary[int, NameTag] = {}         # other player -> the name over their head
var _phones: Dictionary[int, RemotePhone] = {}         # other player -> the phone in their hand
var _yard_lit: Dictionary[int, bool] = {}    # other player -> their body is lit by the yard's light
var _pc_told: bool = false                   # the PC is being switched by another computer's word
var _station_users: Dictionary[StringName, int] = {}   # station -> who stands at it (one at a time)
## What the arrival did, for the autotest: knock times, greetings, seats, walking times, rescues.
var _arrival_log: Dictionary = {"knock_s": [], "greetings": [], "intros": [], "seats": {}, "walk_s": {}, "rescues": 0, "all_seated_line": "",
		"door_opens": 0, "door_shuts": 0, "door_most": 0.0, "leaf_most_deg": 0.0, "came_from_m": [], "door_at_entry": []}


func _ready() -> void:
	CharacterWounds.clear_scene_stains()
	_start_mode = EveningStart.take()
	_me = Net.my_id()
	mirror = Net.is_client()
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--autotest="):
			_autotest_dir = arg.trim_prefix("--autotest=")
		elif arg.begins_with("--shots="):
			_menu_shots = true
			_take_menu_shots.call_deferred(arg.trim_prefix("--shots="))
		elif arg == "--range":
			_range_start = true
		elif arg == "--range-no-grab":
			_range_no_grab = true
		elif arg.begins_with("--range-test="):
			_autotest_dir = arg.trim_prefix("--range-test=")
			_range_only = true
		elif arg.begins_with("--threat-test="):
			_autotest_dir = arg.trim_prefix("--threat-test=")
			_threat_only = true
		elif arg == "--threat-sabotage":
			_threat_sabotage = true
		elif arg.begins_with("--grab-test="):
			_autotest_dir = arg.trim_prefix("--grab-test=")
			_grab_only = true
		elif arg == "--grab-sabotage":
			_grab_sabotage = true
		elif arg.begins_with("--evening-fight-test="):
			_autotest_dir = arg.trim_prefix("--evening-fight-test=")
			_evening_fight_only = true
			_start_mode = EveningStart.Mode.TURN
		elif arg == "--evening-fight-sabotage":
			_evening_fight_sabotage = true
		elif arg.begins_with("--range-crowd="):
			_range_crowd = int(arg.trim_prefix("--range-crowd="))
		elif arg.begins_with("--phone-test="):
			_autotest_dir = arg.trim_prefix("--phone-test=")
			_phone_only = true
		elif arg.begins_with("--arrival-test="):
			_autotest_dir = arg.trim_prefix("--arrival-test=")
			_arrival_only = true
		elif arg.begins_with("--station-test="):
			_autotest_dir = arg.trim_prefix("--station-test=")
			_station_only = true
		elif arg.begins_with("--turn-test="):
			_autotest_dir = arg.trim_prefix("--turn-test=")
			_turn_only = true
			_start_mode = EveningStart.Mode.TURN
		elif arg.begins_with("--police-test="):
			_autotest_dir = arg.trim_prefix("--police-test=")
			_police_only = true
			_turn_only = true
			_start_mode = EveningStart.Mode.TURN
		elif arg.begins_with("--night-props-test="):
			_autotest_dir = arg.trim_prefix("--night-props-test=")
			_night_props_only = true
		elif arg.begins_with("--devices-test="):
			_autotest_dir = arg.trim_prefix("--devices-test=")
			_devices_only = true
		elif arg.begins_with("--side-test="):
			_side_test = arg.trim_prefix("--side-test=")
		elif arg.begins_with("--side-out="):
			_autotest_dir = arg.trim_prefix("--side-out=")
	if _start_mode == EveningStart.Mode.RANGE:
		_range_start = true
		_range_no_grab = EveningStart.range_no_grab
		EveningStart.range_no_grab = false
	_build_world()
	if _room.data.is_empty():
		print("GAME_FAIL room assets are missing")
		get_tree().quit(1)
		return
	_build_play()
	_build_ambience()
	_build_hud()
	_build_evening()
	_build_night()
	if Net.is_on():
		_build_net()
	var testing: bool = not _autotest_dir.is_empty()
	_quality = QualitySettings.Preset.HIGH if testing else QualitySettings.load_preset()
	QualitySettings.apply(_quality, _world, _room.environment)
	if testing:
		_container.stretch = false
		_world.size = TEST_SIZE
		_fit_test_view()
		_hint.visible = false
		_room.fire_flicker_enabled = false
		if _phone_only:
			_run_phone_test.call_deferred()
		elif _arrival_only:
			_run_arrival_test.call_deferred()
		elif _station_only:
			_run_station_test.call_deferred()
		elif _police_only:
			_run_police_test.call_deferred()
		elif _range_only:
			_run_range_test.call_deferred()
		elif _threat_only:
			_run_threat_test.call_deferred()
		elif _grab_only:
			_run_grab_test.call_deferred()
		elif _evening_fight_only:
			_run_evening_fight_test.call_deferred()
		elif _turn_only:
			_run_turn_test.call_deferred()
		elif _night_props_only:
			_run_night_props_test.call_deferred()
		elif _devices_only:
			_run_devices_test.call_deferred()
		elif not _side_test.is_empty():
			_run_side_test.call_deferred()
		else:
			_run_autotest.call_deferred()
	else:
		App.set_ui_base()
		get_window().size_changed.connect(_fit_view)
		_fit_view.call_deferred()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## A test in a file of its own (`tests/*_side.gd`): `run(game)` plays and returns what is wrong, one line per fault. It
## hands its key presses to `_unhandled_input` itself; the real mouse and keyboard over the window do not play along.
## Counts the script errors of a side test's run. A test that stops on one returns nothing, or with a typed
## return an empty list, which would read as "no problems".
class ScriptErrorCounter extends Logger:
	var first: String = ""
	var count: int = 0
	var _lock: Mutex = Mutex.new()

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != Logger.ERROR_TYPE_SCRIPT:
			return
		_lock.lock()
		count += 1
		if first.is_empty():
			first = "%s:%d %s" % [file, line, rationale if not rationale.is_empty() else code]
		_lock.unlock()


func _run_side_test() -> void:
	set_process_unhandled_input(false)
	DirAccess.make_dir_recursive_absolute(_autotest_dir)
	await _seconds(1.0)
	var test: RefCounted = (load(_side_test) as GDScript).new()
	var errors: ScriptErrorCounter = ScriptErrorCounter.new()
	OS.add_logger(errors)
	@warning_ignore("unsafe_method_access")
	var result: Variant = await test.run(self)
	OS.remove_logger(errors)
	var problems: PackedStringArray = result if result is PackedStringArray \
			else PackedStringArray(["the test stopped on a script error before its end (see the log)"])
	if errors.count > 0:
		problems.append("%d script errors during the test, the first: %s" % [errors.count, errors.first])
	print("SIDE_OK %s" % _side_test.get_file() if problems.is_empty() else "SIDE_FAIL %s" % "; ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)


## The mode this evening started in (`EveningStart`).
func start_mode() -> EveningStart.Mode:
	return _start_mode


## The local player presses the wall switch by the door: both rockers go to `on` as a command to the state, which
## the room then shows (the pendant, the fairy lights and, from them, the neon with its flicker). Returns whether
## anything changed; pressing it to the state it is in does nothing. The arrival intro calls this at its light step,
## and again with `true` when it is skipped.
func press_wall_switch(on: bool = true) -> bool:
	return _state.request_wall_switch(_me, on)


## The 3D view at the window's own pixels (the 2D around it is scaled to the window).
func _fit_view() -> void:
	UiKit.fit_native(_container, _world)


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# A hum still playing when the game quits now and then keeps its stream alive past the exit ("resources still in
	# use", about one run in ten of the intro logic test).
	if _neon_hum != null:
		_neon_hum.stop()
		_neon_hum.stream = null


# --------------------------------------------------------------------------------------------
# Building the scene
# --------------------------------------------------------------------------------------------

func _build_world() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# A Control stops mouse events by default; this one covers the whole window, so the mouse
	# would never reach _unhandled_input (no looking around, no clicks).
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_container = SubViewportContainer.new()
	_container.stretch = true
	_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_container)
	_world = SubViewport.new()
	_world.own_world_3d = true
	_world.audio_listener_enable_3d = true      # off by default in a SubViewport: the 3D sounds would be silent
	_world.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_container.add_child(_world)
	_room = ClubhouseRoom.new()
	_room.name = "Room"
	_room.spawn_static_props = false
	_world.add_child(_room)


## The neon's hum at the neon (it plays only while the neon gives light, see `_process`).
func _build_ambience() -> void:
	_neon_hum = AudioStreamPlayer3D.new()
	_neon_hum.name = "NeonHum"
	_neon_hum.stream = NEON_HUM
	_neon_hum.unit_size = NEON_HUM_UNIT_SIZE
	_neon_hum.max_distance = NEON_HUM_MAX_DISTANCE
	_world.add_child(_neon_hum)
	_neon_hum.global_position = ClubhouseRoom._vec(_room.data.get("neon", {}).get("center", [0.0, 2.03, -3.64]))
	_door_sound = AudioStreamPlayer3D.new()
	_door_sound.name = "DoorSound"
	_door_sound.unit_size = 2.0
	_world.add_child(_door_sound)
	_door_sound.global_position = _door_inside() + Vector3(0.0, 1.2, FriendWalk.DOOR_DEPTH)


func _build_play() -> void:
	_room.build_collision()
	_room.set_fire_level(0.0)
	_state = ClubhouseState.new(EveningStart.is_dark(_start_mode))
	if EveningStart.wall_switch_pressed(_start_mode):
		# The arrival pressed the wall switch before this scene began; nothing listens to the state yet.
		for switch_id: String in ClubhouseState.WALL_SWITCHES:
			_state.switches[switch_id] = true
	if _start_mode == EveningStart.Mode.TURN:
		_state.stove.make_burning()
	_state.prop_picked.connect(_on_prop_picked)
	_state.prop_released.connect(_on_prop_released)
	_state.prop_broke.connect(_on_prop_broke)
	_state.prop_knocked.connect(_on_prop_knocked)
	_state.seat_taken.connect(_on_seat_taken)
	_state.seat_left.connect(_on_seat_left)

	_prop_holder = Node3D.new()
	_prop_holder.name = "Props"
	_world.add_child(_prop_holder)
	for definition: Dictionary in _room.prop_definitions():
		var body: PropBody = PropBody.create(definition, _room)
		_prop_holder.add_child(body)
		body.broke.connect(_on_body_broke)
		body.knocked.connect(_on_body_knocked)
		body.pulled_away.connect(_on_body_pulled_away)
		_props[body.prop_id] = body
		_state.register_prop(body.prop_id, body.kind)

	var zones: Node3D = Node3D.new()
	zones.name = "Zones"
	_world.add_child(zones)
	var stove: Dictionary = _room.data.get("stove", {})
	if not stove.is_empty():
		var front: Vector3 = ClubhouseRoom._vec(stove["front"])
		var box: Array = stove["size"]
		zones.add_child(InteractZone.create(InteractZone.KIND_STOVE, "", Vector3(float(box[0]), float(box[1]), float(box[2])),
				Transform3D(Basis(Vector3.UP, atan2(front.x, front.z)), ClubhouseRoom._vec(stove["position"]))))
	var crate: Dictionary = _room.fixture_box("crate")
	if not crate.is_empty():
		# Wider than the crate, but only a few millimetres above its lid: what lies on the lid (the crowbar) is aimed
		# at before the crate.
		var over_lid: float = 0.004
		zones.add_child(InteractZone.create(InteractZone.KIND_CRATE, "",
				(crate["size"] as Vector3) + Vector3(STATION_MARGIN * 2.0, over_lid, STATION_MARGIN * 2.0),
				(crate["transform"] as Transform3D).translated(Vector3.UP * over_lid * 0.5)))
	var window: Dictionary = _room.data.get("window", {})
	if not window.is_empty():
		var normal: Vector3 = ClubhouseRoom._vec(window["normal"])
		zones.add_child(InteractZone.create(InteractZone.KIND_CURTAINS, "", Vector3(float(window["width"]) + 1.0, float(window["height"]) + 0.7, 0.36),
				Transform3D(Basis(Vector3.UP, atan2(normal.x, normal.z)), ClubhouseRoom._vec(window["center"]) + normal * 0.14)))
	# The front window's curtains: the same kind as the east window's, told apart by the id "front".
	var front_window: Dictionary = _room.data.get("front_window", {})
	if _room.has_front_curtains() and not front_window.is_empty():
		var front_normal: Vector3 = ClubhouseRoom._vec(front_window["normal"])
		# A little narrower than the east zone (+0.6, not +1.0) so it keeps clear of the door's and the wall switch's zones.
		zones.add_child(InteractZone.create(InteractZone.KIND_CURTAINS, FRONT_CURTAINS_ID, Vector3(float(front_window["width"]) + 0.6, float(front_window["height"]) + 0.7, 0.36),
				Transform3D(Basis(Vector3.UP, atan2(front_normal.x, front_normal.z)), ClubhouseRoom._vec(front_window["center"]) + front_normal * 0.14)))
	for seat_id: String in _room.seat_ids():
		var seat: Transform3D = _room.seat_transform(seat_id)
		zones.add_child(InteractZone.create(InteractZone.KIND_SEAT, seat_id, Vector3(0.5, 0.95, 0.5),
				Transform3D(seat.basis, seat.origin + Vector3.UP * 0.475)))
		_state.register_seat(seat_id)
	_build_stations(zones)
	_controls = RoomControls.new()
	_controls.name = "RoomControls"
	_world.add_child(_controls)
	_controls.setup(_room, _state, zones, func() -> void: _enter_station(_record_player))
	_record_player = _controls.record_player
	_build_tea(zones)
	if _room.stove != null:
		_stove_station = StoveStation.new()
		_stove_station.name = "StoveStation"
		_world.add_child(_stove_station)
		_stove_station.setup(_room, _state)
		_stove_station.done.connect(func() -> void:
			if _station == _stove_station:
				_leave_station())
		_stove_audio = StoveAudio.new()
		_stove_audio.name = "StoveAudio"
		_world.add_child(_stove_audio)
		_stove_audio.setup(_room, _state)
	if EveningStart.is_dark(_start_mode):
		# The room starts with the lights the state says (all off); the rockers already follow the state.
		for light_id: String in DARK_START_LIGHTS:
			_room.set_light_level(light_id, 1.0 if _state.light_on(light_id) else 0.0)

	_player = PlayerController.new()
	_player.name = "Player"
	_player.participant_id = _me
	_player.world_mask |= ClubhouseRoom.PHYSICS_PLAYER
	var saved: CharacterAppearance = CharacterStore.load_character() if _autotest_dir.is_empty() else null
	_player.appearance = saved if saved != null else CharacterAppearance.new()
	if Net.is_on():
		_player.appearance.display_name = Net.name_of(_me)
	_world.add_child(_player)
	var spawn: Transform3D = _room.spawn_transform()
	_player.place_at(spawn.origin, spawn.basis.z)
	if _start_mode == EveningStart.Mode.ARRIVAL:
		_player.place_at(_room.door_inside(EveningStart.DOORWAY_DEPTH), _room.door_outside(0.0) - _room.door_outside(1.0))
	elif _start_mode == EveningStart.Mode.ARRIVED:
		# Exactly where the arrival's camera ended: in the character's eyes at the wall switch, looking at the neon.
		_player.place_at(EveningStart.stand_at, EveningStart.look_at - EveningStart.stand_at)
		_player.look_at_point(EveningStart.look_at)
	_participants[_player.participant_id] = _player
	if Net.is_on():
		_build_other_players()
	else:
		_build_friends()
	_build_card_table()
	_build_phone()


## The arcade and the old PC: working machines in the room that the player stands at (station focus).
## Their state is local to this machine (not part of `ClubhouseState`); the scores are saved on disk.
func _build_stations(zones: Node3D) -> void:
	var screens: Dictionary = _room.data.get("screens", {})
	var data_dir: String = "user://"
	if not _autotest_dir.is_empty():
		# The test plays with its own score table, never with the player's.
		data_dir = STATION_TEST_DIR
		DirAccess.make_dir_recursive_absolute(STATION_TEST_DIR)
		if FileAccess.file_exists(STATION_TEST_DIR.path_join("arcade.json")):
			DirAccess.remove_absolute(STATION_TEST_DIR.path_join("arcade.json"))
	var arcade: Dictionary = _room.data.get("arcade", {})
	if not arcade.is_empty() and screens.has("arcade"):
		_arcade = ArcadeMachine.new()
		_arcade.name = "Arcade"
		_world.add_child(_arcade)
		var scores: ArcadeScores = ArcadeScores.new(data_dir.path_join("arcade.json"))
		scores.load_file()
		var screen: Dictionary = screens["arcade"]
		_arcade.setup(_room.model_mesh(String(screen["mesh"])), _corners_of(screen["corners"]), scores)
		_arcade.set_powered(_state.plugs["arcade"], true)
		_state.plug_changed.connect(func(socket_id: String, _plugged: bool) -> void:
			if socket_id == "arcade":
				_arcade.set_powered(_state.socket_live("arcade")))
		zones.add_child(InteractZone.create(InteractZone.KIND_ARCADE, "", _box_of(arcade["size"]), ClubhouseRoom.transform_from(arcade["transform"])))
	var pc: Dictionary = _room.data.get("pc", {})
	if not pc.is_empty() and screens.has("pc"):
		_pc = RetroPc.new()
		_pc.name = "RetroPc"
		_world.add_child(_pc)
		var screen: Dictionary = screens["pc"]
		_pc.setup(_room, _room.model_mesh(String(screen["mesh"])), _corners_of(screen["corners"]), pc)
		_pc.power_changed.connect(_on_pc_power_changed)
		zones.add_child(InteractZone.create(InteractZone.KIND_PC_TOWER, "", _box_of(pc["tower"]["size"]),
				ClubhouseRoom.transform_from(pc["tower"]["transform"])))
		zones.add_child(InteractZone.create(InteractZone.KIND_PC_MONITOR, "", _box_of(pc["monitor"]["size"]),
				ClubhouseRoom.transform_from(pc["monitor"]["transform"])))


static func _corners_of(values: Array) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	for corner: Variant in values:
		out.append(ClubhouseRoom._vec(corner as Array))
	return out


## A zone's box from a size in room.json, a little larger, so the aim finds the zone before the furniture.
static func _box_of(values: Array) -> Vector3:
	return Vector3(float(values[0]), float(values[1]), float(values[2])) + Vector3.ONE * STATION_MARGIN * 2.0


## The player steps up to a station. In a network game one player at a time: the host gives the place away.
func _enter_station(station: Node3D) -> void:
	if station == null or _station != null:
		return
	if _net != null:
		var place: StringName = _station_name(station)
		if mirror:
			net_out.emit(&"station", [place], 0)
		else:
			_give_station(place, _me)
		return
	if station == _tea_station:
		_tidy_tea()
	_stand_at_station(station)


func _station_name(station: Node3D) -> StringName:
	if station == _arcade:
		return &"arcade"
	if station == _record_player:
		return &"gramophone"
	if station == _tea_station:
		return &"tea"
	return &"stove" if station == _stove_station else &"pc"


func _station_of(place: StringName) -> Node3D:
	match place:
		&"arcade":
			return _arcade
		&"gramophone":
			return _record_player
		&"stove":
			return _stove_station
		&"tea":
			return _tea_station
	return _pc


## Whether somebody else stands at the station.
func _station_busy(place: StringName) -> bool:
	return int(_station_users.get(place, 0)) != 0 and int(_station_users.get(place, 0)) != _me


## Host: `who` gets the station when nobody has it.
func _give_station(place: StringName, who: int) -> void:
	if int(_station_users.get(place, 0)) != 0:
		return
	if place == &"tea":
		_tidy_tea()
	net_out.emit(&"station", [place, who], 0)
	_take_station(place, who)


func _take_station(place: StringName, who: int) -> void:
	_station_users[place] = who
	if place == &"gramophone":
		_state.turntable_user = who
	if who == _me:
		if _station == null and _state.seat_of(_me).is_empty() and not _player.is_focused():
			_stand_at_station(_station_of(place))
		else:
			_free_station(place)


## The player at this computer has left the station.
func _free_station(place: StringName) -> void:
	if _net == null:
		return
	if mirror:
		net_out.emit(&"station_free", [place], 0)
	else:
		_station_freed(place, _me)


func _station_freed(place: StringName, who: int) -> void:
	if int(_station_users.get(place, 0)) != who:
		return
	_station_users.erase(place)
	if place == &"gramophone":
		_state.turntable_user = 0
	if not mirror:
		net_out.emit(&"station_free", [place, who], 0)


func _stand_at_station(station: Node3D) -> void:
	_station = station
	var view: Transform3D
	var fov: float
	if station == _arcade:
		view = _arcade.focus_view()
		fov = ArcadeMachine.FOCUS_FOV
		_arcade.enter()
	elif station == _record_player:
		view = _record_player.focus_view()
		fov = _record_player.focus_fov()
	elif station == _stove_station:
		view = _stove_station.focus_view()
		fov = _stove_station.focus_fov()
	elif station == _tea_station:
		view = _tea_station.focus_view()
		fov = _tea_station.focus_fov()
	else:
		view = _pc.focus_view()
		fov = RetroPc.FOCUS_FOV
		_pc.enter()
	_player.enter_focus(view, fov, 0.45, true)
	if station == _record_player:
		# After the camera: the pointer starts in the middle of the view the player now sees.
		_record_player.enter()
	elif station == _tea_station:
		_tea_station.enter(_player.participant_id)
	elif station == _stove_station:
		# A piece of wood carried to the stove is in the hand game's hand; the carried body hides meanwhile.
		var carried: PropBody = _props.get(_state.held_prop(_player.participant_id))
		var piece: String = ""
		if carried != null and carried.kind == ClubhouseState.KIND_LOG:
			piece = carried.mesh_names[0]
			carried.visible = false
		_stove_station.enter(_player.participant_id, piece)
	_crosshair.visible = false
	_prompt.offset_bottom = PROMPT_BOTTOM_FOCUS
	if _autotest_dir.is_empty():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _leave_station() -> void:
	if _station == null:
		return
	if _station == _arcade:
		_arcade.leave()
	elif _station == _record_player:
		_record_player.leave()
	elif _station == _tea_station:
		_tea_station.leave()
	elif _station == _stove_station:
		_stove_station.leave()
		var carried: PropBody = _props.get(_state.held_prop(_player.participant_id))
		if carried != null:
			carried.visible = true
	else:
		_pc.leave()
	_free_station(_station_name(_station))
	_station = null
	_player.leave_focus()
	_crosshair.visible = not _menu.visible
	_prompt.offset_bottom = PROMPT_BOTTOM
	if _autotest_dir.is_empty():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## A key while the player stands at the arcade or sits at the PC (Esc was handled). Returns whether it was used.
func _station_key(event: InputEventKey) -> bool:
	if _station == _arcade:
		return _arcade.key(event)
	if _station == _record_player:
		return _record_player.key(event)
	if _station == _stove_station:
		return _stove_station.key(event)
	if _station == _tea_station:
		if event.pressed and not event.echo and event.physical_keycode == KEY_E:
			_leave_station()
			return true
		return _tea_station.key(event)
	return _pc.key(event)


func _station_mouse(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if _station == _pc:
		if event is InputEventMouseMotion:
			_pc.mouse_motion((event as InputEventMouseMotion).screen_relative * GameSettings.mouse_sensitivity())
		elif event is InputEventMouseButton:
			_pc.mouse_button(event as InputEventMouseButton)
	elif _station == _record_player:
		if event is InputEventMouseMotion:
			_record_player.mouse_motion((event as InputEventMouseMotion).screen_relative * GameSettings.mouse_sensitivity())
		elif event is InputEventMouseButton:
			_record_player.mouse_button(event as InputEventMouseButton)
	elif _station == _stove_station:
		if event is InputEventMouseMotion:
			_stove_station.mouse_motion((event as InputEventMouseMotion).screen_relative * GameSettings.mouse_sensitivity())
		elif event is InputEventMouseButton:
			_stove_station.mouse_button(event as InputEventMouseButton)
	elif _station == _tea_station:
		if event is InputEventMouseMotion:
			_tea_station.mouse_motion((event as InputEventMouseMotion).screen_relative * GameSettings.mouse_sensitivity())
		elif event is InputEventMouseButton:
			_tea_station.mouse_button(event as InputEventMouseButton)
	elif event is InputEventMouseButton:
		_arcade.mouse_button(event as InputEventMouseButton)


## "Vypnout počítač" (or the tower's button) while the player sits at the PC: the player gets up.
func _on_pc_power_changed(on: bool) -> void:
	if _net != null and not _pc_told and _state.power:
		net_out.emit(&"pc", [on], 0)
	if not on and _station == _pc:
		_leave_station()


func _station_prompt() -> String:
	if _station == _record_player:
		return _record_player.prompt()
	if _station == _stove_station:
		return _stove_station.prompt()
	if _station == _tea_station:
		return _tea_station.prompt()
	return _arcade.prompt() if _station == _arcade else _pc.prompt()


# --------------------------------------------------------------------------------------------
# Tea
# --------------------------------------------------------------------------------------------

func _build_tea(zones: Node3D) -> void:
	if not _room.data["anchors"].has("tea_counter"):
		return
	_tea_view = TeaView.new()
	_tea_view.name = "TeaView"
	_world.add_child(_tea_view)
	_tea_view.setup(_room, _state, _props)
	_tea_station = TeaStation.new()
	_tea_station.name = "TeaStation"
	_world.add_child(_tea_station)
	_tea_station.setup(_room, _state, _tea_view)
	_state.tea_sipped.connect(_on_tea_sipped)
	var frame: Transform3D = ClubhouseRoom.transform_from(_room.data["anchors"]["tea_counter"])
	# The worktop with what stands on it, the cabinet above it, and the cabinet's door wherever it stands open.
	zones.add_child(InteractZone.create(InteractZone.KIND_TEA, "worktop", Vector3(1.46, 0.42, 0.60), frame.translated_local(Vector3(0.0, 0.16, 0.30))))
	zones.add_child(InteractZone.create(InteractZone.KIND_TEA, "cabinet", Vector3(0.76, 0.58, 0.27), frame.translated_local(Vector3(-0.36, 0.80, 0.135))))
	var leaf: MeshInstance3D = _room.devices.part(TeaView.DOOR)
	var bounds: AABB = leaf.mesh.get_aabb().grow(0.01)
	leaf.add_child(InteractZone.create(InteractZone.KIND_TEA, "door", bounds.size, Transform3D(Basis.IDENTITY, bounds.get_center())))


## The player looks at the worktop or the cabinet: what they see there can be used on foot (`TeaStation.foot_options`), and
## [E] steps up to the worktop where it has nothing else to do.
func _tea_options(zone: InteractZone, held: String, out: Dictionary[StringName, Dictionary]) -> void:
	if _tea_station == null or (_gun != null and _gun.has_gun):
		return
	var camera: Camera3D = _player.active_camera()
	var here: Dictionary[StringName, Dictionary] = _tea_station.foot_options(_me, held, camera.global_position, -camera.global_basis.z)
	if here.has(VERB_PRIMARY):
		out.erase(VERB_SECONDARY)
	out.merge(here, true)
	var other: bool = not held.is_empty() and not _is_vessel(held)
	if out.has(VERB_INTERACT) or other or zone.id == "door":
		return
	if _station_busy(&"tea"):
		if not out.has(VERB_INFO):
			out[VERB_INFO] = {"text": STATION_BUSY}
		return
	out[VERB_INTERACT] = {"text": "Vařit čaj", "run": func() -> void: _enter_station(_tea_station)}


func _is_vessel(prop_id: String) -> bool:
	return _state.prop_kind(prop_id) in PropBody.VESSEL_KINDS


## The kettle or a mug in the hand is stood down, not thrown: only an empty one, with nothing to stand it on in reach, can
## fly.
func _vessel_options(player: PlayerController, held: String, out: Dictionary[StringName, Dictionary]) -> void:
	var who: int = player.participant_id
	var put: Callable = func() -> void: _state.request_release(who, ClubhouseState.RELEASE_PUT)
	var full: bool = _state.tea.level(held) > 0.0 if _state.tea.mugs.has(held) else _state.tea.water > 0.0
	var hit: Dictionary = player.aim_hit(false)
	var thrown: Dictionary = out.get(VERB_PRIMARY, {})
	out[VERB_PRIMARY] = {"text": "Postavit", "run": put}
	if not full and (hit.is_empty() or (hit["normal"] as Vector3).y <= 0.7) and thrown.has("hold"):
		out[VERB_PRIMARY]["hold_text"] = thrown["hold_text"]
		out[VERB_PRIMARY]["hold"] = thrown["hold"]


## The kettle in the hand at the stove: onto the hot plate.
func _kettle_to_stove_option(who: int, out: Dictionary[StringName, Dictionary]) -> void:
	if _state.tea.water < TeaState.WATER_MIN:
		out[VERB_INFO] = {"text": "Nejdřív napusť do konve vodu"}
		return
	var put: Callable = func() -> void:
		_state.request_set_down(who, ClubhouseRoom.transform_from(_room.data["anchors"]["kettle_stove"]), TeaState.SPOT_STOVE)
		if who == _me and _state.stove_heat() < COLD_STOVE:
			_show_notice("V kamnech se netopí, voda se neohřeje")
	out[VERB_INTERACT] = {"text": "Postavit konev na kamna", "run": put}
	out[VERB_PRIMARY] = {"text": "Postavit konev na kamna", "run": put, "quiet": true}
	out.erase(VERB_SECONDARY)


## The mug in the hand: a sip, or first the bag out of it. With a friend at the table under the crosshair the mug
## is handed to them instead.
func _drink_option(who: int, mug: String, out: Dictionary[StringName, Dictionary]) -> void:
	if _drinks.has(who):
		return
	if _state.can_sip_tea(who):
		var friend: int = _friend_to_serve() if who == _me else 0
		if friend != 0:
			out[VERB_INTERACT] = {"text": SERVE_TEXT % _participant_name(friend), "run": func() -> void: serve_tea(friend)}
			return
		out[VERB_INTERACT] = {"text": "Napít se", "run": func() -> void: _state.request_tea_sip(who)}
	elif _state.tea.has_bag(mug):
		out[VERB_INTERACT] = {"text": "Vytáhnout pytlík", "run": func() -> void: _state.request_tea_bag(who, mug, false)}


func _participant_name(participant: int) -> String:
	var body: PlayerController = _participants.get(participant)
	return body.appearance.display_name if body != null and body.appearance != null else ""


## The friend the local player looks at from within `reach` (the nearest to the crosshair, at most `aim_deg` off
## it), or 0. Friends are the solo game's; a network game has none.
func _friend_looked_at(reach: float, aim_deg: float) -> int:
	var best: int = 0
	var best_angle: float = deg_to_rad(aim_deg)
	var eye: Vector3 = _player.eye_position()
	var view: Vector3 = _player.view_direction()
	for friend: int in _friend_order:
		var body: PlayerController = _participants.get(friend)
		if body == null or _outside.has(friend):
			continue
		var to: Vector3 = body.eye_position() - Vector3.UP * 0.2 - eye
		if to.length() > reach:
			continue
		var angle: float = view.angle_to(to)
		if angle < best_angle:
			best = friend
			best_angle = angle
	return best


## The seated friend the local player could hand the mug in their hand to now, or 0: nobody under the crosshair, the
## friend still has a mug from before, or the night has begun.
func _friend_to_serve() -> int:
	if mirror or _net != null or _friend_order.is_empty() or (_night != null and _night.is_running()) \
			or (_fight != null and _fight.running):
		return 0
	var friend: int = _friend_looked_at(SERVE_REACH, SERVE_AIM_DEG)
	if friend == 0 or _state.seat_of(friend).is_empty():
		return 0
	for serve: Dictionary in _served.values():
		if int(serve["friend"]) == friend:
			return 0
	return friend


## How a friend finds the tea, as an event of `reactions.json`. The limits are those of the player's own first sip
## (`SIP_TASTE`): `strength` 0 = water, 1 = good, 2 = bitter; `steam` 0 = it went cold.
## A friend who likes their tea strong or weak (`taste`, their sheet) moves the limits (`FriendSheets.tea_verdict`).
static func tea_verdict(strength: float, steam: float, taste: String = "any") -> String:
	return FriendSheets.tea_verdict(strength, steam, taste)


## The local player hands the mug of tea they carry to `friend` at the table: the mug goes to the nearest free place on
## the table on the friend's side, the friend takes a sip, says how the tea is and drinks the rest sip by sip
## (`_tick_served`). Solo only. Returns whether the mug went.
func serve_tea(friend: int) -> bool:
	var mug: String = _state.held_prop(_me)
	var body: PropBody = _props.get(mug)
	var drinker: PlayerController = _participants.get(friend)
	if body == null or drinker == null or _state.prop_kind(mug) != ClubhouseState.KIND_MUG or not _state.can_sip_tea(_me) \
			or _state.seat_of(friend).is_empty():
		return false
	var center: Vector3 = _room.table_center()
	var side: Vector3 = Vector3(drinker.global_position.x - center.x, 0.0, drinker.global_position.z - center.z).normalized()
	var at: Vector3 = _table_vessel_place(body, center + side * TABLE_VESSEL_RING, _player)
	if not _state.request_release(_me, ClubhouseState.RELEASE_PUT):
		return false
	# The release stood the mug where the player looked; its place is the table, by the friend.
	body.put_on(at, atan2(side.x, side.z), true)
	_served[mug] = {"friend": friend, "wait": SERVE_FIRST_SIP_SEC, "tasted": false, "verdict": "", "verdict_in": -1.0}
	return true


## The friends drink the tea they were handed: the first sip soon, with a word about the tea once it is down, then a
## sip now and then until the mug is empty or somebody takes it away.
func _tick_served(delta: float) -> void:
	for mug: String in _served.keys():
		var serve: Dictionary = _served[mug]
		var friend: int = serve["friend"]
		if not _state.prop_exists(mug) or _state.holder_of(mug) != 0 or _state.seat_of(friend).is_empty() or _outside.has(friend):
			_served.erase(mug)
			continue
		if float(serve["verdict_in"]) >= 0.0:
			serve["verdict_in"] = float(serve["verdict_in"]) - delta
			if float(serve["verdict_in"]) < 0.0:
				room_event(String(serve["verdict"]), friend)
		serve["wait"] = float(serve["wait"]) - delta
		if float(serve["wait"]) > 0.0 or _table_sips.has(mug):
			continue
		if not _state.can_table_sip(friend, mug):
			if float(serve["verdict_in"]) < 0.0:
				_served.erase(mug)          # drunk up, or somebody put a bag in
			continue
		if not bool(serve["tasted"]):
			serve["tasted"] = true
			serve["verdict"] = tea_verdict(_state.tea.strength(mug), _state.tea.mug_steam(mug),
					_friend_sheets.liking(_sheet_index(friend), "tea") if _friend_sheets != null else "any")
			serve["verdict_in"] = SIP_UP_SEC + SIP_DRINK_SEC
		_state.request_table_sip(friend, mug)
		serve["wait"] = randf_range(SERVE_NEXT_SIP_SEC.x, SERVE_NEXT_SIP_SEC.y)


## The mug on the table that the seated local player points at and can drink from, or "": under the pointer in the
## card view, under the crosshair when looking round from the chair.
func _table_mug_under_pointer() -> String:
	if _tea_view == null or _state.seat_of(_me).is_empty():
		return ""
	var camera: Camera3D = _player.active_camera()
	var point: Vector2 = _container.get_local_mouse_position() if _player.is_focused() else _container.size * 0.5
	var from: Vector3 = camera.project_ray_origin(point)
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from + camera.project_ray_normal(point) * 3.0,
			ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_PROPS, [_player.get_rid()])
	var body: PropBody = _player.get_world_3d().direct_space_state.intersect_ray(query).get("collider") as PropBody
	if body == null or body.kind != ClubhouseState.KIND_MUG or _table_sips.has(body.prop_id) or not _state.can_table_sip(_me, body.prop_id):
		return ""
	var away: Vector3 = body.global_position - _player.global_position
	return body.prop_id if Vector2(away.x, away.z).length() <= TABLE_SIP_REACH else ""


## A sip from a mug that stands on the table: the mug goes up to the mouth of whoever drinks and back to its place.
## Whoever simulates the things moves it; the others see it follow.
func _tick_table_sips(delta: float) -> void:
	for mug: String in _table_sips.keys():
		var sip: Dictionary = _table_sips[mug]
		var body: PropBody = _props.get(mug)
		var drinker: PlayerController = _participants.get(int(sip["who"]))
		var before: float = sip["time"]
		var time: float = before + delta
		sip["time"] = time
		var whole: float = SIP_UP_SEC + SIP_DRINK_SEC + SIP_DOWN_SEC
		if body == null or drinker == null or body.is_carried():
			_table_sips.erase(mug)
			continue
		var home: Transform3D = sip["home"]
		if time >= whole:
			body.set_down(home, bool(sip["stay"]))
			_table_sips.erase(mug)
			continue
		if before < SIP_UP_SEC and time >= SIP_UP_SEC and _tea_view != null:
			_tea_view.play(&"sip", drinker.eye_position() - Vector3.UP * 0.08)
		var up: float = smoothstep(0.0, SIP_UP_SEC, time) * (1.0 - smoothstep(SIP_UP_SEC + SIP_DRINK_SEC, whole, time))
		var toward: Vector3 = (drinker.eye_position() - home.origin).slide(Vector3.UP).normalized()
		var mouth: Vector3 = drinker.eye_position() - Vector3.UP * TABLE_SIP_BELOW_EYE - toward * TABLE_SIP_BEFORE_MOUTH
		var lean: float = up * lerpf(SIP_LEAN.y, SIP_LEAN.x, _tea_view.shown_level(mug) if _tea_view != null else 0.5)
		body.global_transform = Transform3D(Basis(Vector3.UP.cross(toward).normalized(), lean) * home.basis, home.origin.lerp(mouth, up))


func _on_tea_sipped(participant: int, mug: String) -> void:
	if _state.holder_of(mug) == 0 and not mirror and _props.has(mug) and not _table_sips.has(mug):
		var body: PropBody = _props[mug]
		_table_sips[mug] = {"who": participant, "time": 0.0, "home": body.global_transform, "stay": body.freeze}
		body.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		body.freeze = true
	_drinks[participant] = 0.0
	if _tea_view != null:
		_tea_view.hold_level(mug, SIP_UP_SEC + 0.1)
	if participant != _me:
		return
	var left: float = _state.tea.level(mug)
	if left <= 0.0:
		_show_notice("Dopito.")
	elif left > 1.0 - 1.5 / TeaState.SIPS:
		# What the tongue says after the first sip: how strong, and whether it went cold.
		var strength: float = _state.tea.strength(mug)
		var taste: int = 0 if strength < 0.12 else (1 if strength < 0.75 else (2 if strength < 1.45 else 3))
		_show_notice((SIP_TASTE_COLD if _state.tea.mug_steam(mug) <= 0.0 else SIP_TASTE)[taste])


## The hands of everybody who carries a mug: near the body, and up to the mouth for a sip.
func _tick_drinks(delta: float) -> void:
	if _tea_view == null:
		return
	for participant: int in _participants:
		var player: PlayerController = _participants[participant]
		var mug: String = _state.held_prop(participant)
		if _state.prop_kind(mug) != ClubhouseState.KIND_MUG:
			_drinks.erase(participant)
			var kettle: bool = _state.prop_kind(mug) == ClubhouseState.KIND_KETTLE
			player.hold_at = PlayerController.HOLD_KETTLE if kettle else PlayerController.HOLD_POINT
			if player == _player:
				player.hold_at += THROW_DRAW * throw_wind_up()
			player.hold_upright = 1.0 if kettle else 0.0
			player.hold_tilt = 0.0
			continue
		var up: float = 0.0
		if _drinks.has(participant):
			var before: float = _drinks[participant]
			var time: float = before + delta
			_drinks[participant] = time
			if before < SIP_UP_SEC and time >= SIP_UP_SEC:
				_tea_view.play(&"sip", player.eye_position() - Vector3.UP * 0.08)
			up = smoothstep(0.0, SIP_UP_SEC, time) * (1.0 - smoothstep(SIP_UP_SEC + SIP_DRINK_SEC, SIP_UP_SEC + SIP_DRINK_SEC + SIP_DOWN_SEC, time))
			if time >= SIP_UP_SEC + SIP_DRINK_SEC + SIP_DOWN_SEC:
				_drinks.erase(participant)
		player.hold_upright = 1.0 - up
		player.hold_at = PlayerController.HOLD_MUG.lerp(PlayerController.HOLD_DRINK, up)
		player.hold_tilt = up * lerpf(SIP_LEAN.y, SIP_LEAN.x, _tea_view.shown_level(mug))


## The other real players: bodies that go where their own computers say. Nobody else is here in a network game.
func _build_other_players() -> void:
	var order: Array[int] = Net.ids()
	for participant: int in order:
		if participant == _me:
			continue
		var other: PlayerController = PlayerController.new()
		other.name = "Player_%d" % participant
		other.participant_id = participant
		other.has_view = false
		other.remote = true
		other.appearance = CharacterAppearance.from_dict(Net.players[participant].get("look", {}))
		other.appearance.display_name = Net.name_of(participant)
		_world.add_child(other)
		other.place_at(OUTSIDE, Vector3.FORWARD)
		other.visible = false                    # until the first pose comes from their computer
		_participants[participant] = other
	# Side by side, not one in another: the first stands where the evening starts, the others next to them.
	var index: int = order.find(_me)
	if index > 0:
		var forward: Vector3 = _player.view_direction()
		forward = Vector3(forward.x, 0.0, forward.z).normalized()
		var side: Vector3 = forward.cross(Vector3.UP)
		var step: Vector2 = START_STEPS[(index - 1) % START_STEPS.size()]       # x to the right, y ahead
		_player.place_at(_player.global_position + side * step.x + forward * step.y, forward)


## The friends at the table: participants like the player, driven by nobody's keyboard.
func _build_friends() -> void:
	var catalog: CharacterCatalog = CharacterCatalog.load_default()
	if catalog == null:
		return
	# Who the friends are is data: one sheet each (`FriendSheets`, data/social/friends.json).
	_friend_sheets = FriendSheets.new()
	for problem: String in _friend_sheets.setup(FriendSheets.read_file()):
		push_error("FriendSheets: %s: %s" % [FriendSheets.DEFAULT_FILE, problem])
	var taken_names: PackedStringArray = PackedStringArray([_player.appearance.display_name])
	var seats: PackedStringArray = PackedStringArray()
	var sheet_of: PackedInt32Array = PackedInt32Array()
	var looks: Array[CharacterAppearance] = []
	for sheet_index: int in range(_friend_sheets.count()):
		var sheet: Dictionary = _friend_sheets.sheet(sheet_index)
		var seat_id: String = sheet["seat"]
		if not _state.seat_is_free(seat_id):
			continue
		var look: CharacterAppearance = CharacterGenerator.random_appearance(int(sheet["look_seed"]), catalog, FRIEND_AGES)
		if not String(sheet["name"]).is_empty():
			look.display_name = sheet["name"]
		# The player took the friend's name: somebody else of the generator's comes instead, as before the sheets.
		for attempt: int in range(1, 8):
			if not taken_names.has(look.display_name):
				break
			look = CharacterGenerator.random_appearance(int(sheet["look_seed"]) + attempt * 101, catalog, FRIEND_AGES)
		taken_names.append(look.display_name)
		seats.append(seat_id)
		sheet_of.append(sheet_index)
		looks.append(look)
	# Around one table everybody wears something else.
	CharacterGenerator.spread_outfits(looks, _player.appearance, catalog, FRIEND_OUTFIT_SEED)
	for index: int in seats.size():
		var participant: int = LOCAL_PARTICIPANT + 1 + index
		var friend: PlayerController = PlayerController.new()
		friend.name = "Friend_%s" % seats[index]
		friend.participant_id = participant
		friend.has_view = false
		friend.world_mask = ClubhouseRoom.PHYSICS_WORLD        # friends walk in through the doorway
		friend.appearance = looks[index]
		_world.add_child(friend)
		_participants[participant] = friend
		_friend_order.append(participant)
		_friend_sheet[participant] = sheet_of[index]
		_seat_wish[participant] = seats[index]
		# The name over a friend's head, shown when looked at once they have said it (`_introduce`).
		var tag: NameTag = NameTag.new()
		tag.name = "FriendTag_%d" % participant
		_world.add_child(tag)
		tag.setup(friend, looks[index].display_name)
		_friend_tags[participant] = tag
		if _friends_come_in():
			_park_outside(friend)
			_outside.append(participant)
		else:
			_introduced[participant] = true        # an evening that starts at the table: everybody knows everybody
			_state.request_sit(participant, seats[index])
	_point_friends_at_player()
	_room_reactions = RoomReactions.new()
	for problem: String in _room_reactions.setup(RoomReactions.read_file(), 2026 if not _autotest_dir.is_empty() else randi()):
		push_error("RoomReactions: %s: %s" % [RoomReactions.DEFAULT_FILE, problem])
	_climate = RoomClimate.new()
	_climate.settle(_state.stove.output())
	_climate.cooled_down.connect(func() -> void: room_event("cooled_down"))


## The friends' warmth: the room's (it follows the stove with a delay and the open door lets it out), or the
## stove's own where nobody keeps the room's climate (a network game).
func _room_warmth() -> float:
	return _climate.warmth() if _climate != null else _state.stove_heat()


## The room warms and cools; once a second: is it too hot, or does the open door make a draught? A friend says so
## (how often is the event's cooldown in `reactions.json`).
func _tick_climate(delta: float) -> void:
	if _climate == null:
		return
	_climate.tick(delta, _state.stove.output(), _room.get_door_open(), _door_user_open)
	_climate_check -= delta
	if _climate_check > 0.0:
		return
	_climate_check = 1.0
	# Music with the knob at its top for a while: somebody asks to turn it down.
	var loud: bool = _state.turntable.playing() and _state.turntable.is_loud()
	_loud_for = _loud_for + 1.0 if loud else 0.0
	if _climate.hot:
		room_event("too_hot")
	elif _climate.is_draughty():
		room_event("door_draught")
	elif _loud_for >= LOUD_MUSIC_AFTER_SEC:
		room_event("music_loud")


## Something happened in the room that the friends may notice: one of them says a line with a face, by
## `data/social/reactions.json` (`RoomReactions`). `target` names the friend it was done to. Anybody may call it,
## a scripted evening too. Solo only: a network game has no friends of this kind. True when somebody reacted.
func room_event(event: String, target: int = -1) -> bool:
	if _room_reactions == null or mirror or _net != null or (_night != null and _night.is_running()) \
			or (_fight != null and _fight.running):
		return false
	# Who is in the room, and of those who has something to say about it: a friend who minds it speaks up first, one
	# who enjoys it never complains (their sheets' likes).
	var here: PackedInt32Array = PackedInt32Array()
	for participant: int in _friend_order:
		if not _outside.has(participant):
			here.append(_sheet_index(participant))
	var present: Array[Dictionary] = []
	for sheet_index: int in _friend_sheets.speakers(here, event):
		present.append({"id": _friend_sheet.find_key(sheet_index), "character": _friend_sheets.temperament(sheet_index),
				"lines": _friend_sheets.own_lines(sheet_index, event)})
	var got: Dictionary = _room_reactions.fire(event, present, target)
	if got.is_empty():
		return false
	var who: int = int(got["friend"])
	var text: String = String(got["text"])
	var face: int = int(got["face"])
	var talk_seat: int = _talk_participants.find(who) if _talk != null else -1
	if talk_seat >= 0:
		# At the cards the friend speaks through the table's talk: one voice at a time, the face by the table.
		for seat: int in range(_talk.seat_count()):
			if seat == talk_seat or bool(got["mood_all"]):
				_talk.nudge(seat, float(got["nalada"]), float(got["pohoda"]))
		_talk.say(talk_seat, text, face, event, int(got["priority"]))
	else:
		_say_evening_line(who, text, TableTalk.line_seconds(text))
		var friend: PlayerController = _participants.get(who)
		if face >= 0 and friend != null and friend.rig != null:
			friend.rig.set_expression(face as CharacterRig.ExpressionState)
			_reaction_faces[who] = FACE_ANSWER_SEC
	room_event_noticed.emit(event, who)
	return true


## The index of a friend's sheet (`FriendSheets`), or the friend's place in the order when they have none.
func _sheet_index(participant: int) -> int:
	return int(_friend_sheet.get(participant, _friend_order.find(participant)))


## A friend who came in says their name, once (their sheet's own way, or a shared one); from then on the name
## shows over their head when the player looks at them.
func _introduce(participant: int) -> void:
	_introduced[participant] = true
	var friend: PlayerController = _participants.get(participant)
	if friend == null or friend.appearance == null or _friend_sheets == null:
		return
	var line: String = _friend_sheets.intro_line(_sheet_index(participant), friend.appearance.display_name, _life_rng.randf())
	if not line.is_empty():
		_say_evening_line(participant, line, GREETING_SEC)
		(_arrival_log["intros"] as Array).append(line)


## Friends who came in say their names when nobody else is speaking; the names over their heads follow the look.
func _tick_introductions(delta: float) -> void:
	for participant: int in _intro_due.keys():
		_intro_due[participant] -= delta
		if _intro_due[participant] <= 0.0 and _evening_line.is_empty() and (_talk == null or _talk.current().is_empty()):
			_intro_due.erase(participant)
			_introduce(participant)
	for participant: int in _friend_tags:
		var friend: PlayerController = _participants.get(participant)
		var gone: bool = not _introduced.has(participant) or _outside.has(participant) or friend == null or not friend.visible \
				or _player.is_focused()
		_friend_tags[participant].seen_from(_player.eye_position(), _player.view_direction(), gone, delta)


## The face a reaction put on a friend away from the cards relaxes after a moment.
func _tick_reactions(delta: float) -> void:
	if _room_reactions == null:
		return
	_room_reactions.tick(delta)
	for who: int in _reaction_faces.keys():
		_reaction_faces[who] -= delta
		if _reaction_faces[who] <= 0.0:
			_reaction_faces.erase(who)
			var friend: PlayerController = _participants.get(who)
			if friend != null and friend.rig != null and (_talk == null or not _talk_participants.has(who)):
				friend.rig.set_expression(CharacterRig.ExpressionState.NEUTRAL)


func _point_friends_at_player() -> void:
	for participant: int in _participants:
		if participant != LOCAL_PARTICIPANT and not Net.is_on():
			_participants[participant].rig.set_eye_target(_player.head())


## The friends come in one by one after the start (G3 slice B). The phone test and the menu pictures keep
## them at the table from the start.
func _friends_come_in() -> bool:
	return not _phone_only and not _menu_shots and _start_mode != EveningStart.Mode.TURN and _start_mode != EveningStart.Mode.FIGHT


## A friend before it comes in: out of sight, no body in the world, not running.
func _park_outside(friend: PlayerController) -> void:
	friend.place_at(OUTSIDE, Vector3.FORWARD)
	friend.visible = false
	friend.collision_layer = 0
	friend.collision_mask = 0
	friend.process_mode = Node.PROCESS_MODE_DISABLED


## The evening's plan (`EveningPlan`): the friends' messages into the group thread, their knocks, the
## objective line. Nothing to plan when the friends sit from the start.
func _build_evening() -> void:
	if _outside.is_empty() and (not Net.is_on() or _start_mode == EveningStart.Mode.TURN):
		return
	var testing: bool = not _autotest_dir.is_empty()
	_evening = EveningPlan.new()
	var problems: PackedStringArray = _evening.setup(EveningPlan.read_file(), _friend_order.size(), 2026 if testing else randi(),
			EVENING_TEST_SPEED if testing else 1.0)
	for problem: String in problems:
		push_error("evening.json: %s" % problem)
	if Net.is_on():
		return          # real players write for themselves and come on their own
	_evening.message_due.connect(func(role: String, text: String) -> void: _phone.device.os.messages.post("parta", role, text))
	_evening.knocked.connect(_on_friend_knocked)


# --------------------------------------------------------------------------------------------
# The turn of the evening (plan_konec_vecera, K1): the same game goes on, in the dark
# --------------------------------------------------------------------------------------------

func _build_night() -> void:
	_night = NightTurn.new()
	_night.stage_changed.connect(_on_night_stage)
	_night.line.connect(_on_night_line)
	_night.window_blow.connect(_on_window_blow)
	_night.hint.connect(_show_notice)
	_night.figures_sent.connect(_on_figures_sent)
	_yard = NightYard.new()
	_yard.name = "NightYard"
	_world.add_child(_yard)
	_yard.setup(_room)
	_yard.preload_arena()
	_state.power_changed.connect(_on_power_changed)
	_phone.device.os.test_requested.connect(_on_phone_test)
	_phone.device.os.messages.message_added.connect(_on_any_message)
	_torch = _make_torch(_player)
	_torch_sound = AudioStreamPlayer.new()
	_torch_sound.name = "TorchSound"
	_torch_sound.stream = TORCH_SOUND
	_torch_sound.volume_db = -8.0
	add_child(_torch_sound)
	_build_boarding()
	_build_crate_and_gun()
	if _start_mode == EveningStart.Mode.TURN and not _turn_only and not _evening_fight_only:
		_turn_due = TURN_START_SEC
	elif _start_mode == EveningStart.Mode.FIGHT:
		get_tree().create_timer(0.4).timeout.connect(_start_evening_fight_instant)


## A hand torch at the eyes of `player`, switched off.
func _make_torch(player: PlayerController) -> SpotLight3D:
	var torch: SpotLight3D = SpotLight3D.new()
	torch.name = "Torch"
	torch.light_color = TORCH_COLOR
	torch.light_energy = TORCH_ENERGY
	torch.spot_range = TORCH_RANGE
	torch.spot_angle = TORCH_ANGLE
	torch.spot_angle_attenuation = 0.8
	torch.spot_attenuation = 1.1
	torch.shadow_enabled = false
	torch.light_cull_mask = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC | NightYard.LAYER_YARD
	torch.visible = false
	player.head().add_child(torch)
	torch.position = Vector3(0.16, -0.14, -0.10)
	return torch


## The door's lock and the windows' boards: their zones sleep until the night asks for them.
func _build_boarding() -> void:
	var zones: Node = _world.get_node_or_null("Zones")
	if zones == null:
		return
	for child: Node in zones.get_children():
		var zone: InteractZone = child as InteractZone
		if zone != null and zone.kind == InteractZone.KIND_CURTAINS:
			_night_zones["curtains:" + ("front_window" if zone.id == FRONT_CURTAINS_ID else "window")] = zone
	for key: String in BOARDS_ON:
		var info: Dictionary = _room.data.get(key, {})
		if info.is_empty():
			continue
		var boards: NightBoards = NightBoards.new()
		boards.name = "Boards_" + key
		_world.add_child(boards)
		boards.setup(_room, key, BOARDS_ON[key], float(BOARDS_CLEAR.get(key, 0.0)))
		boards.board_placed.connect(_on_board_placed)
		boards.board_torn.connect(_on_board_torn)
		boards.blow.connect(_on_board_blow)
		boards.finished.connect(_on_window_boarded.bind(key))
		_boards[key] = boards
		var normal: Vector3 = boards.inward()
		var board_zone: InteractZone = InteractZone.create(InteractZone.KIND_BOARDING, key,
				Vector3(float(info["width"]) + 0.5, float(info["height"]) + 0.5, 0.16),
				Transform3D(Basis(Vector3.UP, atan2(normal.x, normal.z)), boards.centre() + normal * 0.12))
		board_zone.collision_layer = 0
		zones.add_child(board_zone)
		_night_zones["board:" + key] = board_zone
	var door: Dictionary = _room.data.get("door", {})
	if door.has("center") and door.has("inward"):
		var inward: Vector3 = ClubhouseRoom._vec(door["inward"])
		var door_zone: InteractZone = InteractZone.create(InteractZone.KIND_DOOR, "", Vector3(_room.door_width(), _room.door_height(), 0.38),
				Transform3D(Basis(Vector3.UP, atan2(inward.x, inward.z)),
				ClubhouseRoom._vec(door["center"]) + Vector3.UP * _room.door_height() * 0.5 - inward * 0.04))
		zones.add_child(door_zone)
		_night_zones["door"] = door_zone
		_door_zone_rest = door_zone.transform


## The turn of the evening (`NightTurn`), for the tests.
func night() -> NightTurn:
	return _night


func yard() -> NightYard:
	return _yard


func is_player_outside() -> bool:
	return _player_outside


## Whether the local player can open or close the front door themselves during the evening.
func can_use_door() -> bool:
	return _yard != null and FinaleArena.assets_available() \
			and (_night == null or _night.stage <= NightTurn.Stage.MESSAGE or _night.stage == NightTurn.Stage.OPEN)


func toggle_door() -> bool:
	if not can_use_door():
		return false
	if _ask(&"door"):
		return true
	if not _door_user_open:
		if not _yard.ensure_evening_yard(_state.stove_lit, _evening_window_light(), _state.power):
			return false
		_door_user_open = true
	else:
		_door_user_open = false
	_tell(&"door", [_door_user_open])
	return true


func toggle_gate() -> bool:
	if _yard == null or not _yard.has_arena() or _yard.is_dark():
		return false
	if _ask(&"gate"):
		return true
	_swing_gate(not _gate_user_open)
	_tell(&"gate", [_gate_user_open])
	return true


func _swing_gate(open: bool) -> void:
	_gate_user_open = open
	if _gate_sound == null:
		_gate_sound = AudioStreamPlayer3D.new()
		_gate_sound.name = "GateSound"
		_gate_sound.unit_size = 2.0
		_world.add_child(_gate_sound)
	_gate_sound.global_position = _yard.gate_position() + Vector3.UP * 0.9
	_gate_sound.stream = DOOR_SOUNDS[&"door_open" if _gate_user_open else &"door_close"]
	_gate_sound.play()


func _evening_window_light() -> float:
	return clampf(0.70 * _room.get_light_level("pendant") + 0.22 * _room.get_light_level("fairy")
			+ 0.08 * _room.get_light_level("floor_lamp"), 0.0, 1.0)


## Starts the turn now: Mum's message goes out and the yard gets ready. False when it already runs or the player is out.
func start_turn() -> bool:
	if mirror:
		return false
	if _anybody_outside():
		_show_notice("Nejdřív se vrať do klubovny" if _net == null else "Nejdřív se všichni vraťte do klubovny")
		return false
	if not _night.start():
		return false
	_turn_due = -1.0
	_yard.prepare()
	_phone.device.os.messages.post(MUM_THREAD, "mama", NightTurn.MESSAGE_TEXT, "night_alert")
	_tell(&"night_message", [])
	return true


func torch_on() -> bool:
	return _torch != null and _torch.visible


func set_torch(on: bool) -> void:
	if _torch == null or on == _torch.visible:
		return
	_torch.visible = on
	_torch_sound.play()


func _on_phone_test(what: StringName) -> void:
	if what == &"turn":
		start_turn()
	elif what == &"range":
		start_range()


## Starts the shooting range (`grab_on = false` keeps the gun-tuning mode; `wave_mode = false` uses the legacy stream).
func start_range(grab_on: bool = true, wave_mode: bool = true, crowd_target: int = 0, use_first_ring: bool = false) -> bool:
	if _range == null or _fight == null or _fight.running or _gun == null or _player.mode != PlayerController.Mode.ROAM \
			or not FinaleArena.assets_available():
		return false
	if not _yard.is_dark():
		_yard.go_dark(_state.stove_lit)
	var stand: Vector3 = _fight.stand_point()
	if stand == Vector3.INF:
		return false
	if not _state.held_prop(_me).is_empty():
		_state.request_release(_me, ClubhouseState.RELEASE_PUT)
	_player.place_at(stand, NightRange.FACING)
	_player.world_mask |= ClubhouseRoom.PHYSICS_PLAYER | FinaleArena.PHYSICS_PARTY | FinaleArena.PHYSICS_ZOMBIE
	_player.collision_mask = _player.world_mask
	_player_outside = true
	# Out here the moon lights the player's hands and the gun, as it lights the dead.
	NightYard.mark_yard(_player)
	if _room.environment != null:
		_room.environment.fog_depth_begin = NightYard.DARK_FOG_OUTSIDE_BEGIN
	if not _gun.has_gun:
		_gun.take(_player.active_camera().global_transform * Transform3D(Basis.IDENTITY, NightGun.VIEW_LOWERED))
	NightYard.mark_yard(_gun)
	_gun.endless = true
	return _range.start(grab_on, wave_mode, crowd_target, use_first_ring)


func _on_any_message(thread_id: String, message: Dictionary) -> void:
	if thread_id == MUM_THREAD and String(message.get("text", "")) == NightTurn.MESSAGE_TEXT:
		_mum_posted = true


## A card round ended, or the third one is underway: the turn comes during the third round of Kabo.
func _on_match_event(event: Dictionary) -> void:
	if not _autotest_dir.is_empty() or mirror:
		return
	if String(event.get("type", "")) == "score_written":
		_rounds_done += 1
	elif _rounds_done >= 2 and _turn_due < 0.0 and not _night.is_running() \
			and _card_rules != null and _card_rules.phase == CardGameRules.Phase.PLAY:
		_turn_due = THIRD_ROUND_TURN_SEC


func _tick_night(delta: float) -> void:
	if _night == null:
		return
	if _turn_due >= 0.0 and not mirror and not _night.is_running() and not _anybody_outside():
		_turn_due -= delta
		if _turn_due < 0.0:
			start_turn()
	if _blackout_stand_left >= 0.0:
		_blackout_stand_left -= delta
		if _blackout_stand_left < 0.0 and not _state.seat_of(_me).is_empty() and _station == null:
			_get_up()
	var read: bool = _mum_posted and _phone.device.os.messages.unread(_night_thread) == 0
	_night.tick(delta, read, looking_out_front() if mirror else _anybody_looks_out(), _yard.at_door())
	# Organic distant police siren: begins from far down the lane as soon as the player approaches grandpa's crate.
	if _night.stage == NightTurn.Stage.CRATE and _police != null and _police.phase == NightPolice.Phase.IDLE \
			and _crate != null and _player != null and _autotest_dir.is_empty():
		var flat_d: float = INF
		for participant: int in _participants:
			var near: Vector3 = _participants[participant].global_position - _crate.global_position
			flat_d = minf(flat_d, Vector2(near.x, near.z).length())
		if flat_d <= 2.85 and not mirror:
			_police.start_distant_approach()
			_night.notify_distant_siren()


func _tick_outside(delta: float) -> void:
	_room.set_dark_eyes(move_toward(_room.dark_eyes(), _room.darkness(), delta / DARK_EYES_SEC))
	if _yard == null or not _yard.has_arena():
		return
	if not _yard.is_dark():
		_yard.sync_evening(_state.stove_lit, _evening_window_light(), _state.power)
		_gate_amount = move_toward(_gate_amount, 1.0 if _gate_user_open else 0.0, delta / GATE_SWING_SEC)
		_yard.set_gate_open(smoothstep(0.0, 1.0, _gate_amount), not _player_in_gate())
	var outward: Vector3 = _room.door_outside(1.0) - _room.door_outside(0.0)
	var dist_out: float = (_player.global_position - _room.door_outside(0.0)).dot(outward)
	var now_outside: bool = _player_outside
	# Outside once three quarters through the wall's thickness; inside again behind its inner face.
	if dist_out > _room.wall_thickness() * 0.75:
		now_outside = true
	elif dist_out < -0.02:
		now_outside = false
	if now_outside != _player_outside:
		_player_outside = now_outside
		NightYard.set_yard_lit(_player.rig, _player_outside)
		if _gun != null:
			NightYard.set_yard_lit(_gun, _player_outside)
		var held_body: PropBody = _props.get(_state.held_prop(_me))
		if held_body != null:
			NightYard.set_yard_lit(held_body, _player_outside)
	if _room.environment != null:
		var fog_target: float = (NightYard.DARK_FOG_OUTSIDE_BEGIN if _player_outside else NightYard.DARK_FOG_INSIDE_BEGIN) \
				if _yard.is_dark() else (FinaleArena.FOG_BEGIN if _player_outside else NightYard.INSIDE_FOG_BEGIN)
		if not _player_outside:
			# The mist is outside: from in here it begins behind the farthest wall in the view, never in the room.
			fog_target = maxf(fog_target, _far_wall_in_view() + FOG_BEHIND_WALL)
		_room.environment.fog_depth_begin = move_toward(_room.environment.fog_depth_begin, fog_target, delta * FOG_BLEND_SPEED)
	_room.set_outside(move_toward(_room.outside_amount(), 1.0 if _player_outside else 0.0, delta * OUTSIDE_LIGHT_SPEED))


## How far the room reaches from the eyes in what the view shows (its middle and its corners).
func _far_wall_in_view() -> float:
	var camera: Camera3D = _player.active_camera()
	var half: Vector3 = Vector3(float(_room.data["room"]["half_x"]), float(_room.data["room"].get("height", 2.6)), float(_room.data["room"]["half_z"]))
	var box: AABB = AABB(Vector3(-half.x, 0.0, -half.z), Vector3(half.x * 2.0, half.y, half.z * 2.0))
	var eye: Vector3 = camera.global_position
	if not box.has_point(eye):
		return 0.0
	var picture: Vector2 = Vector2(_world.size)
	var far: float = 0.0
	for at: Vector2 in FOG_VIEW_POINTS:
		var way: Vector3 = camera.project_ray_normal(picture * at)
		var out: float = INF
		for axis: int in 3:
			if absf(way[axis]) > 0.0001:
				out = minf(out, ((box.end[axis] if way[axis] > 0.0 else box.position[axis]) - eye[axis]) / way[axis])
		far = maxf(far, out)
	return far


func _is_outside(player: PlayerController) -> bool:
	var outward: Vector3 = _room.door_outside(1.0) - _room.door_outside(0.0)
	return (player.global_position - _room.door_outside(0.0)).dot(outward) > _room.wall_thickness() * 0.75


func _anybody_outside() -> bool:
	if _net == null:
		return _player_outside
	for participant: int in _participants:
		if _participants[participant].visible and _is_outside(_participants[participant]):
			return true
	return false


## Somebody looks out of the front window (each computer knows it about its own player). While somebody is still
## outside it does not count: the night would shut the door on them.
func _anybody_looks_out() -> bool:
	if _net == null:
		return looking_out_front()
	if _anybody_outside():
		return false
	if looking_out_front():
		return true
	for participant: int in _pose_flags:
		if (_pose_flags[participant] & POSE_LOOKS_OUT) != 0:
			return true
	return false


func _player_in_doorway() -> bool:
	var outward: Vector3 = _room.door_outside(1.0) - _room.door_outside(0.0)
	var rel: Vector3 = _player.global_position - _room.door_outside(0.0)
	var along_out: float = rel.dot(outward)
	var side_dist: float = absf(rel.dot(outward.cross(Vector3.UP)))
	# The doorway runs through the wall's thickness: a body reaches into it from a little inside the room to the
	# wall's outer face.
	return along_out >= -(PlayerController.BODY_RADIUS + 0.16) and along_out <= PlayerController.BODY_RADIUS + maxf(_room.wall_thickness(), 0.16) \
			and side_dist <= _room.door_width() * 0.5 + PlayerController.BODY_RADIUS


func _player_in_gate() -> bool:
	var mid: Vector3 = _yard.gate_position()
	return absf(_player.global_position.z - mid.z) <= PlayerController.BODY_RADIUS + 0.14 \
			and absf(_player.global_position.x - mid.x) <= 0.90 + PlayerController.BODY_RADIUS


## The player stands at the front window, its curtains open, and looks out.
func looking_out_front() -> bool:
	var window: Dictionary = _room.data.get("front_window", {})
	if window.is_empty() or _state.front_curtains_closed or _phone.is_up() or _menu.visible:
		return false
	var centre: Vector3 = ClubhouseRoom._vec(window["center"])
	var eye: Vector3 = _player.eye_position()
	if eye.z > centre.z or centre.z - eye.z > 2.2 or absf(eye.x - centre.x) > float(window["width"]) * 0.5 + 0.5:
		return false
	return _player.view_direction().dot(Vector3.BACK) > 0.6


func _on_night_stage(stage: NightTurn.Stage) -> void:
	match stage:
		NightTurn.Stage.DARK:
			_door_user_open = false
			_gate_user_open = false
			_state.set_power(false)
			if _player.is_focused() and _station == null:
				_leave_focus()
			if not _state.seat_of(_me).is_empty():
				_blackout_stand_left = BLACKOUT_STAND_SEC
			_yard.go_dark(_state.stove_lit)
			_direct_friends_for_crisis(stage)
		NightTurn.Stage.SEEN:
			_direct_friends_for_crisis(stage)
		NightTurn.Stage.BANGING:
			_yard.set_banging(true)
			_direct_friends_for_crisis(stage)
		NightTurn.Stage.BOARD_FRONT:
			_begin_boarding("front_window")
			_direct_friends_for_crisis(stage)
		NightTurn.Stage.BREAK:
			if _net != null:
				_east_window()          # the others' windows must be there before the first blow is told
			_direct_friends_for_crisis(stage)
		NightTurn.Stage.BOARD_EAST:
			if _east_window() != null:
				_window.break_in()
			_begin_boarding("window")
			_direct_friends_for_crisis(stage)
		NightTurn.Stage.SEALED:
			# The arms are shut out: the hands stay on the boards from outside.
			if _window != null:
				_window.seal()
			var sealed: NightBoards = _boards.get("window")
			if sealed != null and _yard.window_figure != null and _yard.window_figure.action != null:
				_yard.window_figure.action.reach_point = sealed.centre() - sealed.inward() * 0.12
			_direct_friends_for_crisis(stage)
		NightTurn.Stage.CRATE:
			# Ensure any leftover leaning boards are cleared (normal play already used all 7 on the windows).
			_hide_all_leaning_boards()
			_police.prepare()
			_direct_friends_for_crisis(stage)
		NightTurn.Stage.GUNS:
			# Start the patrol car if it wasn't already approaching from afar (e.g. tests or instant unlock).
			if _police.phase == NightPolice.Phase.IDLE:
				_police.start()
			_direct_friends_for_crisis(stage)
		NightTurn.Stage.ARMED:
			_police.prepare()
		NightTurn.Stage.POLICE:
			_police.start()
			_direct_friends_for_crisis(stage)
		NightTurn.Stage.CALL:
			_police.call_out()
			_direct_friends_for_crisis(stage)
		NightTurn.Stage.OPEN:
			_clear_indoor_friend_life()
			_start_evening_fight(false)


## The east window's scene (the blows on the glass, the break, the arms), made when it is first needed. Null
## without that window's boards.
func _east_window() -> NightWindow:
	if _window == null and _boards.has("window") and _yard != null:
		_window = NightWindow.new()
		_window.name = "EastWindow"
		_world.add_child(_window)
		_window.setup(_yard, _boards["window"], _player)
		if _net != null:
			_window.everybody = func() -> Array: return _participants.values()
			_net.add_part(&"window", _window)
	return _window


func _on_window_blow(_count: int) -> void:
	if _east_window() != null:
		_window.blow()


## Grandpa's crate, the pistol that comes out of it and the policeman who comes later.
func _build_crate_and_gun() -> void:
	_crate = NightCrate.new()
	_crate.name = "NightCrate"
	_world.add_child(_crate)
	if _crate.setup(_room):
		_crate.opened.connect(_night.crate_opened)
	else:
		_crate.queue_free()
		_crate = null
	_gun = NightGun.new()
	_gun.name = "NightGun"
	_world.add_child(_gun)
	_gun.setup(_player, _yard)
	_fight_hud = NightFightHud.new()
	_fight_hud.name = "NightFightHud"
	_fight_hud.restart_requested.connect(func() -> void:
		if _fight != null:
			_fight.stop_end_tune(true)
		if _net != null:
			Net.play_again(EveningStart.Mode.TURN)
			return
		if _fight != null and _fight.evening_mode:
			EveningStart.mode = EveningStart.Mode.FIGHT
		else:
			EveningStart.mode = EveningStart.Mode.RANGE
			EveningStart.range_no_grab = _range_no_grab
		App.go_to(App.CLUBHOUSE_SCENE))
	_fight_hud.menu_requested.connect(func() -> void:
		if _fight != null:
			_fight.stop_end_tune(true)
		_to_menu())
	add_child(_fight_hud)
	if _menu != null:
		move_child(_fight_hud, _menu.get_index())
	_fight = NightFight.new()
	_fight.name = "NightFight"
	_fight.spoke.connect(_on_outside_line)
	add_child(_fight)
	_fight.setup(_yard, _player, _gun, _fight_hud)
	_range = NightRange.new()
	_range.name = "NightRange"
	add_child(_range)
	_range.setup(_yard, _player, _fight)
	if _range_start:
		get_tree().create_timer(0.5).timeout.connect(func() -> void: start_range(not _range_no_grab, true))
	_police = NightPolice.new()
	_police.name = "NightPolice"
	_world.add_child(_police)
	_police.setup(_room, _world, _yard)
	_police.finished.connect(_night.police_done)
	_police.said.connect(_on_outside_line)
	_ammo = _make_label(20)
	_ammo.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_ammo.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ammo.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_ammo.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_ammo.offset_right = -28.0
	_ammo.offset_bottom = -24.0
	_ammo.visible = false
	add_child(_ammo)


func night_gun() -> NightGun:
	return _gun


## The player takes a pistol out of the open crate; what was in the hand is put down first.
func take_gun() -> bool:
	if _crate == null or not _crate.gun_there or _gun.has_gun:
		return false
	if not _state.held_prop(_me).is_empty():
		_state.request_release(_me, ClubhouseState.RELEASE_PUT)
	_gun.take(_crate.take_gun())
	_night.gun_taken()
	return true


## The door is unlocked again, when the call comes from outside. False when it is not the moment.
func unlock_door() -> bool:
	if _ask(&"unlock_door"):
		return true
	if _night == null or not _night.unlock_door():
		return false
	_door_user_open = true
	_play_door(&"lock")
	_tell(&"lock", [true])
	return true


func _prepare_friends_for_fight(on_porch: bool) -> Array[PlayerController]:
	var controllers: Array[PlayerController] = []
	var axe_prop: PropBody = _props.get("axe")
	if axe_prop != null:
		axe_prop.visible = false
		axe_prop.freeze = true
		axe_prop.collision_layer = 0
		axe_prop.collision_mask = 0
	for participant: int in _participants:
		if _net != null and not mirror and not _state.seat_of(participant).is_empty():
			_state.request_stand(participant)
	if _crate != null:
		_crate.take_friends_gear()
	var porch_offsets: Array[Vector2] = [Vector2(-1.05, 1.85), Vector2(1.05, 1.95), Vector2(-0.15, 2.75)]
	for idx: int in range(_friend_order.size()):
		var pid: int = _friend_order[idx]
		var friend: PlayerController = _participants.get(pid, null)
		if friend == null:
			continue
		if not _state.seat_of(pid).is_empty():
			_state.request_stand(pid)
		_outside.erase(pid)
		_walks.erase(pid)
		friend.process_mode = Node.PROCESS_MODE_INHERIT
		friend.visible = true
		if friend.rig != null:
			friend.rig.set_eye_target(null)
		if on_porch:
			var po: Vector2 = porch_offsets[idx % porch_offsets.size()]
			var at: Vector3 = _room.door_outside(po.y) + Vector3(po.x, 0.0, 0.0)
			var gy: float = _yard.arena.ground_height(at.x, at.z, at.y) if (_yard != null and _yard.arena != null) else at.y
			friend.place_at(Vector3(at.x, gy + 0.02, at.z), Vector3.BACK)
		else:
			var stand: Vector3 = FRIEND_STANDS[idx % FRIEND_STANDS.size()]
			friend.place_at(stand, _room.door_outside(0.0) - stand)
		controllers.append(friend)
	return controllers


func _start_evening_fight(on_porch: bool = false) -> bool:
	if _fight == null or _fight.running or _yard == null or not _yard.is_dark():
		return false
	_fight.evening_sabotage = _evening_fight_sabotage
	var controllers: Array[PlayerController] = _prepare_friends_for_fight(on_porch)
	_player.world_mask |= ClubhouseRoom.PHYSICS_PLAYER | FinaleArena.PHYSICS_PARTY | FinaleArena.PHYSICS_ZOMBIE
	_player.collision_mask = _player.world_mask
	if _gun != null:
		_gun.endless = false
		if not _gun.has_gun:
			_gun.take(_player.active_camera().global_transform * Transform3D(Basis.IDENTITY, NightGun.VIEW_LOWERED))
	return _fight.start_evening(controllers, _police, _room)


func _start_evening_fight_instant() -> void:
	if _yard == null or not FinaleArena.assets_available():
		return
	EveningStart.ruined = false
	_state.set_power(false)
	_yard.go_dark(_state.stove_lit)
	for key: String in BOARDS_ON:
		var b: NightBoards = _boards.get(key)
		if b != null:
			b.seal_instantly()
	_room.set_curtains_tucked("front_window", 1.0)
	_room.set_curtains_tucked("window", 1.0)
	_door_user_open = true
	_room.set_door_open(1.0)
	_room.set_doorway_solid(false)
	if _police != null:
		_police.place_aftermath_ready(false)
	var porch: Vector3 = _room.door_outside(1.15)
	var gy: float = _yard.arena.ground_height(porch.x, porch.z, porch.y) if _yard.arena != null else porch.y
	_player.place_at(Vector3(porch.x, gy + 0.02, porch.z), Vector3.BACK)
	_player_outside = true
	NightYard.mark_yard(_player)
	if _room.environment != null:
		_room.environment.fog_depth_begin = NightYard.DARK_FOG_OUTSIDE_BEGIN
	if _gun != null and not _gun.has_gun:
		_gun.take(_player.active_camera().global_transform * Transform3D(Basis.IDENTITY, NightGun.VIEW_LOWERED))
	if _gun != null:
		NightYard.mark_yard(_gun)
	_start_evening_fight(true)


func has_crate_key() -> bool:
	return _has_crate_key


func _crate_blocked_by_boards() -> bool:
	var lean: Node3D = _room.fixture("board_0") if _room != null else null
	return lean != null and lean.visible


func _hide_all_leaning_boards() -> void:
	if _room == null:
		return
	for index: int in range(LEANING_BOARDS):
		var lean: Node3D = _room.fixture("board_%d" % index)
		if lean != null:
			lean.visible = false
			if lean is StaticBody3D:
				(lean as StaticBody3D).collision_layer = 0
	_boards_taken = LEANING_BOARDS


## Picks up grandpa's brass key dropped from the shattered vase.
func take_crate_key() -> bool:
	if _has_crate_key or _vase_key_body == null:
		return false
	if _ask(&"take_key"):
		return true
	_tell(&"take_key", [_me])
	_pocket_crate_key(_me)
	return true


## `who` has the key now; it opens the crate for all of them.
func _pocket_crate_key(who: int) -> void:
	_has_crate_key = true
	if _vase_key_zone != null and is_instance_valid(_vase_key_zone):
		_vase_key_zone.collision_layer = 0
	if is_instance_valid(_vase_key_body):
		_vase_key_body.visible = false
		_vase_key_body.collision_layer = 0
		_vase_key_body.freeze = true
		_play_key_sound(_vase_key_body.global_position, KEY_PICKUP_SOUND, -3.0, 1.35)
	_show_notice("Sebral jsi starý klíč" if who == _me else "Starý klíč má %s" % Net.name_of(who))


## Unlocks grandpa's crate padlock using the key from the shattered vase.
func unlock_crate() -> bool:
	if _crate == null or not _has_crate_key or _crate_blocked_by_boards():
		return false
	if _crate.unlock_with_key():
		_player.add_look(0.0, -0.008)
		return true
	return false


## The left button with nothing else to do under the crosshair pulls the trigger (or struggles while grabbed).
func primary_click() -> void:
	if _fight != null and (_fight.is_player_dead() or _fight.is_escaping() or _fight.is_hood_working()):
		return
	if _fight != null and _fight.is_player_grabbed():
		_fight.struggle()
		return
	if not _act(_player, VERB_PRIMARY) and _gun != null and _gun.has_gun:
		_gun.fire()


## Somebody outside the house speaks (the policeman).
func _on_outside_line(speaker: String, text: String) -> void:
	_evening_line = {"name": speaker, "color": OUTSIDE_LINE_COLOR, "text": text, "left": NIGHT_LINE_SEC}


## The crate is pried while the key is held on it, the gun follows what the hands do.
func _tick_crate_and_gun(_delta: float) -> void:
	if _crate != null and _night != null and _night.stage == NightTurn.Stage.CRATE:
		# The lid is held only while the left button is (a test holds it itself); let go, it falls shut.
		if _crate.lifting and not _test_hold and (not _autotest_dir.is_empty() or not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)):
			_crate.end_lift()
	if _fight != null and _fight.evening_mode:
		if _fight.can_fix_hood():
			var e_held: bool = _test_hold or (_autotest_dir.is_empty() and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED \
					and Input.is_physical_key_pressed(KEY_E) and not _menu.visible and not _phone.is_up())
			_fight.set_hood_hold(e_held)
		else:
			_fight.set_hood_hold(false)
	if _gun != null:
		var combat_locked: bool = _fight != null and (_fight.is_player_grabbed() or _fight.is_player_dead() or _fight.is_escaping())
		_gun.set_busy(_phone.is_up() or _menu.visible or _player.is_focused() or _station != null
				or not _state.seat_of(_me).is_empty())
		_ammo.visible = _gun.has_gun and not _menu.visible and not combat_locked
		_ammo.text = _gun.ammo_text()
		# The right button aims when the hands have nothing else to do with it (putting a thing down comes first).
		var held: bool = _test_aim or (_autotest_dir.is_empty() and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
				and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT))
		_gun.aiming = held and _gun.has_gun and not combat_locked and not _options(_player).has(VERB_SECONDARY)
		if combat_locked:
			_crosshair.visible = false
		elif not _menu.visible and not _player.is_focused() and _station == null:
			_crosshair.visible = true
		_tick_crosshair()


## The dot in the middle (or 4-bar FPS crosshair reticle with the pistol in hand): opens with every shot,
## tightens while aiming, and flashes an X hitmarker / killmarker when a round lands.
func _tick_crosshair() -> void:
	var side: float = CROSSHAIR_SIZE
	var colour: Color = Color.WHITE
	if _gun.has_gun:
		side = lerpf(CROSSHAIR_SIZE + CROSSHAIR_BLOOM * _gun.bloom, CROSSHAIR_AIMED, _gun.aim_amount())
		if _gun.hit_flash > 0.0:
			side += (CROSSHAIR_HIT_HEAD if _gun.hit_head else CROSSHAIR_HIT) * _gun.hit_flash
			colour = Color.WHITE.lerp(CROSSHAIR_HIT_COLOR, minf(_gun.hit_flash * 2.0, 1.0))
	if not is_equal_approx(_crosshair.size.x, side):
		_crosshair.size = Vector2(side, side)
		_crosshair.position = -_crosshair.size * 0.5
		(_crosshair.get_theme_stylebox("panel") as StyleBoxFlat).set_corner_radius_all(ceili(side * 0.5))
	_crosshair.modulate = Color(colour.r, colour.g, colour.b, 0.0 if _gun.has_gun else colour.a)
	if _hit_marker != null:
		_hit_marker.sync_reticle(_gun.has_gun, _gun.bloom, _gun.aim_amount(),
				_gun.hit_flash if _gun.has_gun else 0.0, _gun.hit_head, _gun.hit_killed, _crosshair.visible,
				_gun.reload_progress() if _gun.has_gun else 0.0)


## Locks the front door (the night's "Zamkni dveře"). False when it is not the moment.
func lock_door() -> bool:
	if _ask(&"lock_door"):
		return true
	if _night == null or not _night.lock_door():
		return false
	_play_door(&"lock")
	_tell(&"lock", [false])
	return true


## The boards of a window ("front_window" or "window"), null when the room has no such window.
func night_boards(key: String) -> NightBoards:
	return _boards.get(key)


## A window starts being boarded up: its curtains go right aside and stop answering, the boarding answers instead.
func _begin_boarding(key: String) -> void:
	var boards: NightBoards = _boards.get(key)
	if boards == null:
		return
	if mirror:
		pass            # the host pulls the curtains aside
	elif key == "front_window" and _state.front_curtains_closed:
		_state.request_toggle_front_curtains(_me)
	elif key == "window" and _state.curtains_closed:
		_state.request_toggle_curtains(_me)
	_room.set_curtains_tucked(key, 1.0)
	_set_night_zone("curtains:" + key, false)
	_set_night_zone("board:" + key, true)
	boards.begin()


func _set_night_zone(zone_key: String, on: bool) -> void:
	var zone: InteractZone = _night_zones.get(zone_key)
	if zone != null:
		zone.collision_layer = ClubhouseRoom.PHYSICS_INTERACT if on else 0


## The click on a window being boarded up, from where the player looks.
func _board_click(key: String) -> void:
	var boards: NightBoards = _boards.get(key)
	var camera: Camera3D = _player.active_camera()
	if boards != null and camera != null:
		boards.act(camera.global_position, -camera.global_basis.z)


## A board went up on a window: one less leans by the games shelf (taken from the top of the pile).
func _on_board_placed(_index: int) -> void:
	var lean: Node3D = _room.fixture("board_%d" % (LEANING_BOARDS - 1 - _boards_taken))
	_boards_taken += 1
	if lean != null:
		lean.visible = false
		if lean is StaticBody3D:
			if not lean.has_meta(&"layer"):
				lean.set_meta(&"layer", (lean as StaticBody3D).collision_layer)
			(lean as StaticBody3D).collision_layer = 0


## A loose board was torn off its window: it is back on the pile, and a line says what to do about it.
func _on_board_torn(_index: int) -> void:
	_boards_taken = maxi(_boards_taken - 1, 0)
	var lean: Node3D = _room.fixture("board_%d" % (LEANING_BOARDS - 1 - _boards_taken))
	if lean != null:
		lean.visible = true
		if lean is StaticBody3D and lean.has_meta(&"layer"):
			(lean as StaticBody3D).collision_layer = int(lean.get_meta(&"layer"))
	_show_notice(BOARD_TORN_NOTICE)


func _on_board_blow(_home: bool) -> void:
	_yard.answer_blow()


func _on_window_boarded(key: String) -> void:
	_set_night_zone("board:" + key, false)
	_night.window_boarded(key == "front_window")


func _on_figures_sent() -> void:
	_yard.send_figures()


func _on_night_line(friend: int, text: String) -> void:
	var spoken: String = text
	if text == NightTurn.LINE_CRATE:
		if _has_crate_key:
			spoken = "Dědova bedna! Máš ten klíč — odemkni ji!"
		elif _state != null and not _state.prop_exists("vase"):
			spoken = "Dědova bedna! Seber ten klíč ze střepů a odemkni ji!"
	if not _friend_order.is_empty():
		_say_evening_line(_friend_order[friend % _friend_order.size()], spoken, NIGHT_LINE_SEC)


## The mains went off or came back: the machines on sockets follow (the lights follow in `RoomControls`).
func _on_power_changed(_on: bool) -> void:
	if _arcade != null:
		_arcade.set_powered(_state.socket_live("arcade"))
	if _pc != null and not _state.power:
		_pc.set_power(false)


## --turn-test: the turn played from code, with pictures.
func _run_turn_test() -> void:
	DirAccess.make_dir_recursive_absolute(_autotest_dir)
	var problems: PackedStringArray = PackedStringArray()
	await _seconds(1.0)
	await _shot("t01_before", true)
	if not start_turn() or start_turn():
		problems.append("the turn did not start exactly once")
	# Nobody reads the message: the light dies by itself.
	var waited: float = 0.0
	var longest: float = 0.0
	var dark_frame: float = 0.0
	while _night.stage == NightTurn.Stage.MESSAGE and waited < NightTurn.UNREAD_SEC + 12.0:
		var began: int = Time.get_ticks_usec()
		await get_tree().process_frame
		var frame: float = float(Time.get_ticks_usec() - began) / 1000000.0
		waited += frame
		if _night.stage == NightTurn.Stage.MESSAGE:
			longest = maxf(longest, frame)
		else:
			dark_frame = frame
	if not _mum_posted:
		problems.append("Mum's message did not come")
	if _night.stage != NightTurn.Stage.DARK or _state.power:
		problems.append("the light did not die (stage %d, power %s)" % [_night.stage, _state.power])
	for light_id: String in ["pendant", "fairy", "floor_lamp", "neon", "arcade"]:
		if _state.light_on(light_id):
			problems.append("the light '%s' is still on" % light_id)
	if not _yard.is_dark() or _yard.arena == null or _yard.figures.size() != NightYard.WALKERS.size() + 1:
		problems.append("the yard is not ready (%d figures)" % _yard.figures.size())
	await _seconds(1.5)
	await _shot("t02_dark", true)
	if _objective.text != NightTurn.OBJECTIVE_WINDOW:
		problems.append("the objective in the dark is '%s'" % _objective.text)
	set_torch(true)
	await _shot("t03_torch", true)
	if not torch_on():
		problems.append("the torch did not come on")
	set_torch(false)
	# To the front window.
	var window: Dictionary = _room.data["front_window"]
	var centre: Vector3 = ClubhouseRoom._vec(window["center"])
	if looking_out_front():
		problems.append("the player looks out of the window from the door")
	_move_player(Vector3(centre.x - 0.35, 0.0, centre.z - 0.75), Vector3.BACK)
	await _physics_frames(3)
	_player.look_at_point(NightYard.FUSE_BOX)
	await _frames(3)
	if not looking_out_front():
		problems.append("standing at the window is not a look out")
	await _seconds(0.6)
	await _shot("t04_fuse_box", true)
	waited = 0.0
	while _night.stage == NightTurn.Stage.DARK and waited < 3.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	if _night.stage != NightTurn.Stage.SEEN or not _night.figures_out:
		problems.append("the look did not send the figures (stage %d)" % _night.stage)
	await _seconds(5.0)
	_player.look_at_point(Vector3(-2.0, 1.0, 9.0))
	await _shot("t05_figures_coming", true)
	waited = 0.0
	while _night.stage != NightTurn.Stage.BANGING and waited < NightTurn.WALK_MOST_SEC + 4.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	if _night.stage != NightTurn.Stage.BANGING or not _yard.banging:
		problems.append("the banging did not start (stage %d)" % _night.stage)
	if not _yard.at_door():
		problems.append("no figure reached the door (the banging came by the clock)")
	_player.look_at_point(Vector3(-1.6, 1.2, 5.2))
	await _seconds(1.0)
	await _shot("t06_at_the_door", true)
	if _objective.text != NightTurn.OBJECTIVE_DOOR:
		problems.append("the objective at the banging is '%s'" % _objective.text)
	# K3. The door: locked with E.
	var door: Dictionary = _room.data["door"]
	var door_in: Vector3 = ClubhouseRoom._vec(door["inward"])
	await _stand_and_look(ClubhouseRoom._vec(door["center"]) + Vector3.UP * 1.05, door_in, 1.2)
	await _frames(3)
	var lock_offer: String = _prompt_text(_options(_player))
	if lock_offer != "[E] Zamknout":
		problems.append("the door offers '%s'" % lock_offer)
	_act(_player, VERB_INTERACT)
	if _night.stage != NightTurn.Stage.BOARD_FRONT or not _night.door_locked() or lock_door():
		problems.append("the door did not lock exactly once (stage %d)" % _night.stage)
	await _frames(2)
	if _objective.text != NightTurn.OBJECTIVE_BOARD:
		problems.append("the objective after the lock is '%s'" % _objective.text)
	set_torch(true)
	await _board_window_test("front_window", "t07", problems)
	if _night.stage != NightTurn.Stage.BREAK:
		problems.append("the front window's last nail did not end its boarding (stage %d)" % _night.stage)
	# In the quiet something hits the east window twice: a figure at the glass, cracks on the pane.
	var east_boards: NightBoards = _boards.get("window")
	if east_boards != null:
		_move_player(east_boards.centre() * Vector3(1.0, 0.0, 1.0) + east_boards.inward() * 2.3, -east_boards.inward())
		await _physics_frames(3)
		_player.look_at_point(east_boards.centre())
	waited = 0.0
	while (_window == null or _window.blows < 2) and _night.stage == NightTurn.Stage.BREAK and waited < NightTurn.BREAK_AFTER_SEC:
		await get_tree().process_frame
		waited += get_process_delta_time()
	if _window == null or _window.blows != 2 or _window.broken or _window.get_node_or_null("Cracks") == null:
		problems.append("the blows on the east window: %s" % ("no scene" if _window == null else "%d blows, broken %s" % [_window.blows, _window.broken]))
	var glass_before: Node3D = _room.get_node_or_null("Glass_window") as Node3D
	if glass_before == null or not glass_before.visible:
		problems.append("the east window's glass is gone before it breaks")
	await _shot("t08_blows", true)
	waited = 0.0
	while _night.stage == NightTurn.Stage.BREAK and waited < NightTurn.BREAK_AFTER_SEC + 2.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	if _night.stage != NightTurn.Stage.BOARD_EAST or _yard.window_figure == null:
		problems.append("the east window did not break in (stage %d)" % _night.stage)
	await _shot("t08_break", true)
	if _objective.text != NightTurn.OBJECTIVE_BOARD_EAST and _night.stage == NightTurn.Stage.BOARD_EAST:
		await _frames(2)
		if _objective.text != NightTurn.OBJECTIVE_BOARD_EAST:
			problems.append("the objective at the broken window is '%s'" % _objective.text)
	var east: NightBoards = _boards.get("window")
	if east != null:
		var glass: Node3D = _room.get_node_or_null("Glass_window") as Node3D
		if glass != null and glass.visible:
			problems.append("the east window's glass is still there")
		_move_player(east.centre() * Vector3(1.0, 0.0, 1.0) + east.inward() * 1.9 + Vector3(0.0, 0.0, 0.5), -east.inward())
		await _physics_frames(3)
		_player.look_at_point(east.centre())
		await _seconds(1.2)
		await _shot("t08_east_broken", true)
		# The one outside fills the window (its head is in the upper half, not under the sill), its hands are inside
		# the room, and it lunges at whoever comes near.
		var figure: ZombieActor = _yard.window_figure
		if figure != null:
			var head: float = figure.head_point().y - east.centre().y
			print("TURN_WINDOW lift %.2f m, head %.2f m over the middle" % [_yard.window_lift, head])
			if head < -0.05 or head > east.opening().y * 0.5:
				problems.append("the head at the east window is %.2f m over its middle" % head)
		var lunges_before: int = _window.lunges if _window != null else 0
		_move_player(east.centre() * Vector3(1.0, 0.0, 1.0) + east.inward() * 1.15, -east.inward())
		await _physics_frames(3)
		_player.look_at_point(east.centre())
		waited = 0.0
		var lunged_for: float = 0.0
		var nearest: float = INF
		while _window != null and figure != null and lunged_for < 0.5 and waited < 6.0:
			await get_tree().process_frame
			waited += get_process_delta_time()
			if _window.lunges > lunges_before:
				lunged_for += get_process_delta_time()
			# Counted from the glass, as `NightWindow`'s distances are (the wall's thickness does not matter then).
			nearest = minf(nearest, -(figure.global_position - east.centre()).dot(east.inward()) - _room.glass_depth())
		# Where the hands are is judged in the picture: reading the hand bones here gave wrong places (faillog).
		print("TURN_WINDOW at the lunge the body came to %.2f m from the glass" % nearest)
		if _window == null or _window.lunges == lunges_before:
			problems.append("nobody lunged through the east window at the player standing by it")
		elif nearest > NightWindow.LEAN_STAND:
			problems.append("at the lunge the body stayed %.2f m from the glass" % nearest)
		await _shot("t08_lunge", true)
		_move_player(east.centre() * Vector3(1.0, 0.0, 1.0) + east.inward() * 1.9 + Vector3(0.0, 0.0, 0.5), -east.inward())
		await _physics_frames(3)
	await _board_window_test("window", "t09", problems)
	if _night.stage != NightTurn.Stage.SEALED:
		problems.append("both windows boarded did not seal the house (stage %d)" % _night.stage)
	var leaning: int = 0
	for index: int in range(LEANING_BOARDS):
		var lean: Node3D = _room.fixture("board_%d" % index)
		if lean != null and lean.visible:
			leaning += 1
	if leaning != 0:
		problems.append("%d boards still lean by the games shelf" % leaning)
	var at: PackedStringArray = PackedStringArray()
	for figure: ZombieActor in _yard.figures:
		at.append("(%.1f, %.1f)" % [figure.global_position.x, figure.global_position.z])
	print("TURN_REPORT longest frame before the dark %.0f ms, the frame the light dies %.0f ms (the arena %d ms: %s), walk %.1f s, figures at %s" % [
			longest * 1000.0, dark_frame * 1000.0, _yard.dark_msec, _yard.dark_parts, waited, ", ".join(at)])
	print("TURN_OK" if problems.is_empty() else "TURN_FAIL %s" % "; ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)


## Test helper: boards up one window by looking and clicking, as a player would. Pictures `<shot>_loose` and
## `<shot>_boarded`.
func _board_window_test(key: String, shot: String, problems: PackedStringArray) -> void:
	var boards: NightBoards = _boards.get(key)
	if boards == null:
		problems.append("no boards for %s" % key)
		return
	if not boards.active:
		problems.append("the boarding of %s did not start" % key)
		return
	_move_player(boards.centre() * Vector3(1.0, 0.0, 1.0) + boards.inward() * 1.15, -boards.inward())
	await _physics_frames(3)
	# This helper stops for pictures between its clicks; the pushes that tear a waiting board off have their own
	# test (`tests/boards_side.gd`).
	boards.no_pushes = true
	var clicks: int = 0
	var guard: int = 0
	var shown: bool = false
	while not boards.is_done() and guard < 200:
		guard += 1
		_player.look_at_point(boards.next_point())
		await _frames(2)
		if clicks == 0:
			var first: String = _prompt_text(_options(_player))
			if first != "[LTM] %s" % NightBoards.TEXT_PLACE:
				problems.append("%s: the bare window offers '%s'" % [key, first])
			await _shot(shot + "_ghost", true)
		if boards.has_loose_board() and not shown:
			shown = true
			# Looking past the nails does nothing.
			_player.look_at_point(boards.centre())
			await _frames(2)
			var aside: String = _prompt_text(_options(_player))
			if aside != NightBoards.INFO_AIM or _act(_player, VERB_PRIMARY):
				problems.append("%s: beside the nails the board offers '%s'" % [key, aside])
			await _shot(shot + "_loose", true)
			_player.look_at_point(boards.next_point())
			await _frames(2)
			var nail: String = _prompt_text(_options(_player))
			if nail != "[LTM] %s" % NightBoards.TEXT_NAIL:
				problems.append("%s: a nail offers '%s'" % [key, nail])
		boards.hold_swing = clicks == 1
		if _act(_player, VERB_PRIMARY):
			clicks += 1
			await _seconds(0.12)
			if clicks == 2:
				await _shot(shot + "_hammer", true)
				boards.hold_swing = false
		await _seconds(0.2)
	await _seconds(0.3)
	_player.look_at_point(boards.centre())
	await _frames(3)
	await _shot(shot + "_boarded", true)
	var want_clicks: int = boards.slots * (1 + 2 * NightBoards.BLOWS_PER_NAIL)
	if not boards.is_done() or boards.boards_up != boards.slots or clicks != want_clicks:
		problems.append("%s: %d boards of %d up after %d clicks (expected %d)" % [key, boards.boards_up, boards.slots, clicks, want_clicks])
	boards.no_pushes = false
	for sound: StringName in [&"place", &"home"]:
		if int(boards.sounds_played.get(sound, 0)) == 0:
			problems.append("%s: the boarding did not play %s" % [key, sound])


## A picture from a camera put anywhere in the world (tests only).
func _free_shot(shot_name: String, from: Vector3, to: Vector3) -> void:
	var free_camera: Camera3D = Camera3D.new()
	_world.add_child(free_camera)
	free_camera.far = 150.0
	free_camera.fov = 50.0
	free_camera.look_at_from_position(from, to, Vector3.UP)
	free_camera.current = true
	await _frames(3)
	await _shot(shot_name)
	free_camera.current = false
	free_camera.queue_free()
	await _frames(2)


## --police-test: the crate, the pistol and the policeman played from code, with pictures (plan_konec_vecera, K4
## and K5). The lock and the boards have their own test (--turn-test) and are skipped here.
func _run_police_test() -> void:
	DirAccess.make_dir_recursive_absolute(_autotest_dir)
	var problems: PackedStringArray = PackedStringArray()
	await _seconds(1.0)
	start_turn()
	_night._set_stage(NightTurn.Stage.DARK)
	await _seconds(0.5)
	set_torch(true)
	_night._send_figures()
	_night._set_stage(NightTurn.Stage.SEEN)
	if not await _wait_for(func() -> bool: return _night.stage == NightTurn.Stage.BANGING, NightTurn.WALK_MOST_SEC + 6.0):
		problems.append("the banging did not start")
	_night._set_stage(NightTurn.Stage.SEALED)
	if not await _wait_for(func() -> bool: return _night.stage == NightTurn.Stage.CRATE, NightTurn.SEALED_QUIET_SEC + 3.0):
		problems.append("the crate's turn did not come")
	await _frames(2)
	if _objective.text != NightTurn.OBJECTIVE_CRATE:
		problems.append("the objective at the crate is '%s'" % _objective.text)
	if _crate == null:
		problems.append("the room has no crate")
		print("POLICE_FAIL " + "; ".join(problems))
		get_tree().quit(1)
		return
	# K4. The crate wants the key hidden inside the vase.
	var crate: Dictionary = _room.fixture_box("crate")
	var middle: Vector3 = (crate["transform"] as Transform3D).origin
	var crate_size: Vector3 = crate["size"]
	var to_room: Vector3 = Vector3.BACK
	var front: Vector3 = middle + Vector3(0.0, -0.06, crate_size.z * 0.5)
	await _stand_and_look(front, to_room, 1.3)
	await _frames(3)
	var bare: String = _prompt_text(_options(_player))
	if bare != NightCrate.INFO_KEY:
		problems.append("the crate without the key says '%s'" % bare)
	if _crate.model_lock_hidden != 1:
		problems.append("%d surfaces of the crate's model were hidden as its own padlock" % _crate.model_lock_hidden)
	# Break the vase to reveal the key and pick it up.
	var vase: PropBody = _props.get("vase")
	if vase != null:
		_state.report_broken("vase")
		await _seconds(0.35)
	if _vase_key_body == null or not take_crate_key():
		problems.append("breaking the vase did not yield a pickable crate key")
	await _stand_and_look(front, to_room, 1.3)
	await _frames(3)
	var offer: String = _prompt_text(_options(_player))
	if not offer.contains(NightCrate.TEXT_UNLOCK):
		problems.append("the crate with the key offers '%s'" % offer)
	await _shot("p01_prying", true)
	_act(_player, VERB_INTERACT)
	await _seconds(NightCrate.LOCK_DROP_SEC + 0.3)
	if not _crate.lock_off or _crate.is_open:
		problems.append("after key unlock: off %s, open %s" % [_crate.lock_off, _crate.is_open])
	await _shot("p01_lock_off", true)
	# The lid: taken, pulled up a little and let go, it falls shut; pulled all the way, it swings open.
	if not _prompt_text(_options(_player)).contains(NightCrate.TEXT_LIFT):
		problems.append("the crate without its lock offers '%s'" % _prompt_text(_options(_player)))
	_test_hold = true
	primary_click()
	_crate.lift_by(120.0)
	await _frames(4)
	var part_way: float = _crate.lid_deg()
	await _shot("p01_lifting", true)
	_test_hold = false
	await _seconds(1.0)
	if part_way < 8.0 or _crate.is_open or _crate.lid_deg() > 0.5 or _crate.lifting:
		problems.append("the lid let go: %.1f deg up, then %.1f deg, open %s" % [part_way, _crate.lid_deg(), _crate.is_open])
	_test_hold = true
	primary_click()
	for _pull: int in range(8):
		_crate.lift_by(60.0)
		await _frames(2)
	if not await _wait_for(func() -> bool: return _crate.is_open, 2.0):
		problems.append("the crate did not open")
	_test_hold = false
	await _seconds(NightCrate.OPEN_SEC + 0.4)
	if _crate.lid_deg() < NightCrate.OPEN_DEG - 3.0 or _night.stage != NightTurn.Stage.GUNS:
		problems.append("the lid stands at %.1f deg, stage %d" % [_crate.lid_deg(), _night.stage])
	var lid_node: Node3D = _room.fixture("crate_lid")
	if lid_node != null and lid_node.to_global(Vector3.ZERO).y > lid_node.global_transform.translated_local(Vector3(0.0, 0.0, 0.3)).origin.y \
			and lid_node.to_global(Vector3.ZERO).y > lid_node.global_transform.translated_local(Vector3(0.0, 0.0, -0.3)).origin.y:
		problems.append("the lid swung down, not up")
	_move_player(middle * Vector3(1.0, 0.0, 1.0) + to_room * 0.72, -to_room)
	await _physics_frames(3)
	_player.look_at_point(_crate.gun_point())
	await _frames(4)
	await _shot("p02_open", true)
	var take: String = _prompt_text(_options(_player))
	if not take.contains("[E] %s" % NightCrate.TEXT_TAKE):
		problems.append("the open crate offers '%s'" % take)
	_act(_player, VERB_INTERACT)
	await _seconds(NightGun.TAKE_SECONDS + 0.5)
	if not _gun.has_gun or (_night.stage != NightTurn.Stage.POLICE and _night.stage != NightTurn.Stage.CALL) or not _state.held_prop(LOCAL_PARTICIPANT).is_empty() or _crate.gun_there:
		problems.append("the pistol did not come to the hand (stage %d)" % _night.stage)
	# The gun in the evening's controls: a shot into the wall, a reload.
	_move_player(Vector3(0.6, 0.0, 0.9), Vector3.RIGHT)
	await _physics_frames(3)
	_player.look_at_point(Vector3(float(_room.data.get("room", {}).get("half_x", 3.4)), 1.5, 0.9))
	await _seconds(0.5)
	await _shot("p03_gun", true)
	var full: int = _gun.rounds
	primary_click()
	await _frames(2)
	if _gun.rounds != full - 1 or _gun.last_hit != "world":
		problems.append("the shot: %d rounds of %d, it hit '%s'" % [_gun.rounds, full, _gun.last_hit])
	if _ammo.text != _gun.ammo_text() or not _ammo.visible:
		problems.append("the rounds are not shown ('%s')" % _ammo.text)
	await _seconds(0.4)
	var spare: int = _gun.spare
	if not _gun.reload() or _gun.rounds != full or _gun.spare != spare - 1:
		problems.append("the reload: %d rounds, %d spare" % [_gun.rounds, _gun.spare])
	# K5. The policeman, watched from the front window.
	var window: Dictionary = _room.data["front_window"]
	var centre: Vector3 = ClubhouseRoom._vec(window["center"])
	var inward: Vector3 = ClubhouseRoom._vec(window["normal"])
	_move_player(centre * Vector3(1.0, 0.0, 1.0) + inward * 0.75, -inward)
	await _physics_frames(3)
	if not await _wait_for(func() -> bool: return _night.stage == NightTurn.Stage.POLICE, NightTurn.ARMED_QUIET_SEC + 4.0):
		problems.append("the police did not come")
	var stop: Vector3 = _police.car_stop() + Vector3.UP * 1.0
	_player.look_at_point(stop)
	await _seconds(NightPolice.DRIVE_SEC * 0.62)
	await _shot("p04_coming", true)
	if not await _wait_for(func() -> bool: return _police.phase >= NightPolice.Phase.SHOOT, NightPolice.DRIVE_SEC + 8.0):
		problems.append("the policeman did not start shooting")
	_player.look_at_point(stop)
	await _shot("p05_out", true)
	var him: Vector3 = _police.policeman.global_position
	var ahead: Vector3 = -_police.policeman.global_basis.z
	await _free_shot("p05_policeman_front", him + ahead * 2.6 + Vector3(0.9, 1.5, 0.0), him + Vector3.UP * 1.05)
	await _free_shot("p05_policeman_back", him - ahead * 2.4 + Vector3(-1.2, 1.7, 0.0), him + Vector3.UP * 1.05)
	await _free_shot("p05_yard", Vector3(-9.5, 5.5, 20.5), Vector3(-3.0, 0.8, 10.5))
	await _wait_for(func() -> bool: return _police.shots_fired >= 3, 20.0)
	await _shot("p06_shooting", true)
	await _wait_for(func() -> bool: return _police.kills >= 4, 25.0)
	await _free_shot("p06_yard_wave", Vector3(-9.5, 5.5, 20.5), Vector3(-3.0, 0.8, 12.5))
	if not await _wait_for(func() -> bool: return _police.phase >= NightPolice.Phase.RADIO, NightPolice.SHOOT_MOST_SEC + 4.0):
		problems.append("the shooting did not end")
	var standing: int = _yard.living_figures().size()
	if standing > 1:
		problems.append("%d of the dead still stand after the shooting" % standing)
	await _shot("p07_shot_down", true)
	if not await _wait_for(func() -> bool: return _police.phase >= NightPolice.Phase.DOWN, 30.0):
		problems.append("nobody ran the policeman down")
	await _seconds(0.5)
	await _free_shot("p08_grabbed", Vector3(-9.5, 4.0, 19.5), _police.policeman.global_position + Vector3.UP * 0.9)
	await _seconds(NightPolice.FALL_AT + NightPolice.FALL_SEC)
	await _shot("p08_down", true)
	if not _police.policeman_down() or not _police.grabbed:
		problems.append("the policeman did not fall under them (grabbed %s)" % str(_police.grabbed))
	if not await _wait_for(func() -> bool: return _night.stage == NightTurn.Stage.CALL, 20.0):
		problems.append("the call did not come (stage %d)" % _night.stage)
	await _frames(3)
	await _shot("p09_call", true)
	if _objective.text != NightTurn.OBJECTIVE_OUT:
		problems.append("the objective at the call is '%s'" % _objective.text)
	if String(_evening_line.get("text", "")) != NightPolice.LINE_HELP:
		problems.append("the call is not shown ('%s')" % String(_evening_line.get("text", "")))
	if _police.shots_fired < 6 or _police.kills < 3:
		problems.append("the policeman fired %d rounds and killed %d" % [_police.shots_fired, _police.kills])
	for sound: StringName in [&"siren", &"engine", &"car_door", &"shot", &"radio_chatter", &"man_scream", &"man_groan"]:
		if int(_police.sounds_played.get(sound, 0)) == 0:
			problems.append("the police did not play %s" % sound)
	# The policeman close up, for the eye (the camera goes out to him).
	if _police.policeman != null:
		var free_camera: Camera3D = Camera3D.new()
		_world.add_child(free_camera)
		free_camera.far = 120.0
		free_camera.fov = 50.0
		var car: Vector3 = _police.car_stop()
		free_camera.look_at_from_position(car + Vector3(4.2, 1.9, -4.6), car + Vector3(-0.6, 0.6, -0.6), Vector3.UP)
		free_camera.current = true
		await _frames(4)
		await _shot("p10_car_close")
		free_camera.current = false
		free_camera.queue_free()
		await _frames(2)
	# The door is unlocked again.
	var door: Dictionary = _room.data["door"]
	await _stand_and_look(ClubhouseRoom._vec(door["center"]) + Vector3.UP * 1.05, ClubhouseRoom._vec(door["inward"]), 1.2)
	await _frames(3)
	var unlock: String = _prompt_text(_options(_player))
	if unlock != "[E] Odemknout":
		problems.append("the door offers '%s'" % unlock)
	_act(_player, VERB_INTERACT)
	if _night.stage != NightTurn.Stage.OPEN or unlock_door():
		problems.append("the door did not unlock exactly once (stage %d)" % _night.stage)
	print("POLICE_REPORT shots %d, kills %d, sounds %s" % [_police.shots_fired, _police.kills, str(_police.sounds_played)])
	if problems.is_empty():
		print("POLICE_OK")
	else:
		print("POLICE_FAIL " + "; ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)


## --range-test: the shooting range played from code, with pictures (plan_venku_strelba, step V1).
func _run_range_test() -> void:
	DirAccess.make_dir_recursive_absolute(_autotest_dir)
	var problems: PackedStringArray = PackedStringArray()
	await _seconds(1.0)
	if _range_crowd > 0:
		await _measure_range_crowd()
		return
	if not start_range(false, false, 0, true) or start_range(false, false, 0, true):
		problems.append("the range did not start exactly once")
	await _seconds(NightGun.TAKE_SECONDS + 0.6)
	if not await _wait_for(_range.ring_out, 3.0):
		problems.append("the first ring was not placed")
	var stand: Vector3 = _range.stand_point()
	var full: int = _gun.rounds
	if not _gun.has_gun or not _gun.endless or full <= 0:
		problems.append("no endless pistol in the hand (%d rounds)" % full)
	if Vector2(_player.global_position.x - stand.x, _player.global_position.z - stand.z).length() > 0.5:
		problems.append("the player stands at %s, not on the range at %s" % [_player.global_position, stand])
	if _range.up().size() < NightRange.FIRST_RING.size():
		problems.append("only %d of the first ring stand" % _range.up().size())
	await _shot("r01_start", true)
	print("RANGE_RING player %s; %s" % [_player.global_position, _range_places()])
	# They come nearer.
	var target: ZombieActor = _nearest_range_body()
	var far: float = _range_distance(target)
	await _seconds(4.0)
	print("RANGE_RING after 4 s: %s" % _range_places())
	if target == null or far - _range_distance(target) < 1.0:
		problems.append("the nearest one did not come nearer (%.1f m, then %.1f m)" % [far, _range_distance(target)])
	await _shot("r02_coming", true)
	# A round in the chest, then in the head until it falls.
	target = _nearest_range_body()
	if target == null:
		problems.append("nobody to shoot at")
	else:
		var kills: int = _yard.kills
		_player.look_at_point(target.chest_point())
		await _frames(3)
		primary_click()
		await _frames(2)
		if _gun.last_hit == "" or _gun.last_hit == "world":
			problems.append("the round aimed at the chest hit '%s'" % _gun.last_hit)
		await _shot("r03_body_hit", true)
		for _try: int in range(4):
			if not target.is_active():
				break
			await _seconds(0.35)
			_player.look_at_point(target.head_point())
			await _frames(3)
			primary_click()
		await _seconds(0.5)
		if target.is_active() or _yard.kills != kills + 1:
			problems.append("the rounds aimed at the head did not put it down (last hit '%s', %d kills)" % [_gun.last_hit, _yard.kills - kills])
		if _gun.last_hit == String(FinaleState.PART_HEAD) and not target.rig.is_head_gone():
			problems.append("the head kill did not burst the head")
		if CharacterWounds.active_stain_count() < 1:
			problems.append("no blood stain was left on the snow after a kill")
		await _shot("r04_down", true)
	# Penetration check: two zombies lined up; a head shot kills the front one and hits the rear one at half damage.
	var aim_fwd: Vector3 = Vector3(NightRange.FACING.x, 0.0, NightRange.FACING.z).normalized()
	var z_front: ZombieActor = _yard.send_body(_player.global_position + aim_fwd * 3.0, _player.global_position, false, null, &"common", false)
	var z_rear: ZombieActor = _yard.send_body(_player.global_position + aim_fwd * 4.5, _player.global_position, false, null, &"common", false)
	if z_front != null and z_rear != null:
		z_front.speed = 0.0
		z_rear.speed = 0.0
		z_front.place(_player.global_position + aim_fwd * 3.0, -aim_fwd)
		z_rear.place(_player.global_position + aim_fwd * 4.5, -aim_fwd)
		await _frames(4)
		var front_head: Vector3 = z_front.head_point()
		var eye_pos: Vector3 = _player.eye_position()
		var ray_dir: Vector3 = (front_head - eye_pos).normalized()
		var rear_target: Vector3 = front_head + ray_dir * 1.15
		var rear_chest_y: float = z_rear.chest_point().y - z_rear.global_position.y
		z_rear.place(Vector3(rear_target.x, rear_target.y - rear_chest_y, rear_target.z), -aim_fwd)
		_test_aim = true
		_player.look_at_point(front_head)
		await _frames(6)
		var pen_before: int = _gun.penetrations
		primary_click()
		_test_aim = false
		await _frames(1)
		await _shot("r07_flash_and_corpse", true)
		await _seconds(0.35)
		if _gun.penetrations <= pen_before:
			problems.append("penetration: shot through front zombie did not hit rear zombie (%d -> %d)" % [pen_before, _gun.penetrations])
		print("RANGE_PENETRATION front_active=%s front_head_gone=%s rear_active=%s rear_head_gone=%s penetrations=%d" % [
				z_front.is_active(), z_front.rig.is_head_gone(), z_rear.is_active(), z_rear.rig.is_head_gone(), _gun.penetrations])
	# World bullet hole check (aim at ground in front).
	var holes_before: int = _gun.bullet_holes_placed
	_player.look_at_point(_player.global_position + aim_fwd * 4.0 + Vector3.DOWN * 0.1)
	await _frames(3)
	primary_click()
	await _frames(2)
	if _gun.bullet_holes_placed <= holes_before:
		problems.append("world shot left no bullet hole (%d -> %d)" % [holes_before, _gun.bullet_holes_placed])
	# The magazine is shot empty, the gun clicks, the reload fills it and the spare rounds stay full.
	var guard: int = 0
	while _gun.rounds > 0 and guard < 40:
		primary_click()
		guard += 1
		await _seconds(0.3)
	var clicks: int = _gun.dry_clicks
	primary_click()
	if _gun.rounds != 0 or _gun.dry_clicks != clicks + 1:
		problems.append("the empty gun did not click (%d rounds)" % _gun.rounds)
	if not _gun.reload():
		problems.append("the reload did not start")
	await _seconds(2.4)
	if _gun.rounds != full or _gun.spare != full * NightGun.SPARE_MAGAZINES:
		problems.append("after the reload: %d rounds, %d spare" % [_gun.rounds, _gun.spare])
	if _ammo.text.ends_with("[R]"):
		problems.append("the reload key still shows with a full magazine ('%s')" % _ammo.text)
	# Aiming: the gun comes up, the view narrows, and both come back.
	var wide: float = _player.active_camera().fov
	_test_aim = true
	await _seconds(0.6)
	var narrow: float = _player.active_camera().fov
	if _gun.aim_amount() < 0.95 or narrow > wide * (NightGun.AIM_FOV_SCALE + 0.02):
		problems.append("aiming: the gun is %.2f up, the view %.1f of %.1f degrees" % [_gun.aim_amount(), narrow, wide])
	await _shot("r06_aim", true)
	# Nobody stands in the player's face: the dead stop an arm's length away.
	var nearest: float = _range_distance(_nearest_range_body())
	if nearest < NightRange.STAND_OFF - 0.35:
		problems.append("one of the dead stands %.2f m from the player" % nearest)
	_test_aim = false
	await _seconds(0.6)
	if _gun.aim_amount() > 0.05 or absf(_player.active_camera().fov - wide) > 0.3:
		problems.append("after aiming: the gun is %.2f up, the view %.1f of %.1f degrees" % [_gun.aim_amount(), _player.active_camera().fov, wide])
	# The stream goes on.
	await _seconds(8.0)
	if _range.sent <= NightRange.FIRST_RING.size():
		problems.append("nobody came after the first ring (%d sent)" % _range.sent)
	await _shot("r05_stream", true)
	if _gun.tracers < _gun.shots - 2:
		problems.append("only %d tracers for %d shots" % [_gun.tracers, _gun.shots])
	# Nobody pops in: the stream sets off only from places out of the player's sight. The rule itself first: a
	# place 6 m ahead on the lane is seen, the same place behind the back is not.
	var eye: Camera3D = _player.active_camera()
	var ahead: Vector3 = Vector3(-eye.global_basis.z.x, 0.0, -eye.global_basis.z.z).normalized() * 6.0
	var before: Vector3 = _player.global_position + ahead
	var behind: Vector3 = _player.global_position - ahead
	if not _yard.entry_seen(eye, before) or _yard.entry_seen(eye, behind):
		problems.append("the sight rule: ahead seen %s, behind seen %s" % [_yard.entry_seen(eye, before), _yard.entry_seen(eye, behind)])
	if _range.seen_starts > 0:
		problems.append("%d of the stream set off in plain view" % _range.seen_starts)
	if _yard.entry_points().size() < 8:
		problems.append("only %d entry places lie on the walkable ground" % _yard.entry_points().size())
	print("RANGE_ENTRIES %d places, %d off the ground, %d set off in view, %d times no hidden place" % [_yard.entry_points().size(),
			_yard.entries_off, _range.seen_starts, _yard.entries_seen])
	print("RANGE_REPORT sent %d, up %d, kills %d, shots %d, tracers %d, stains %d, holes %d, pen %d" % [_range.sent, _range.up().size(), _yard.kills, _gun.shots, _gun.tracers,
			CharacterWounds.active_stain_count(), _gun.bullet_holes_placed, _gun.penetrations])
	if problems.is_empty():
		print("RANGE_OK")
	else:
		print("RANGE_FAIL " + "; ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)


## --threat-test: verifies Stage F2 (runners, lunge warning & interruption, tough HP, behind alert, waves, anti-stuck).
func _run_threat_test() -> void:
	DirAccess.make_dir_recursive_absolute(_autotest_dir)
	var problems: PackedStringArray = PackedStringArray()
	await _seconds(1.0)
	if not start_range(true, true):
		print("THREAT_FAIL could not start range")
		get_tree().quit(1)
		return
	await _seconds(NightGun.TAKE_SECONDS + 0.5)
	if not await _wait_for(_fight.ring_out, 4.0):
		problems.append("navigation map never became ready")
	# 1. Wave 0 starts with 1 slow shambler and HUD shows wave/kills.
	await _seconds(0.3)
	var beat0: Dictionary = _fight.config.wave_beat(0)
	if int(beat0["count"]) != 1 or float(beat0["runner_share"]) > 0.0:
		problems.append("wave 0 beat is not 1 slow shambler: %s" % str(beat0))
	if not _fight_hud.main_text().begins_with("Vlna 1"):
		problems.append("HUD did not display Vlna 1 ('%s')" % _fight_hud.main_text())
	# Pause automatic wave spawning for deterministic actor checks.
	_fight.wave_mode = false
	for a: ZombieActor in _fight.active_zombies():
		_yard.state.remove_zombie(a.zombie_id)
		a.die(Vector3.BACK, true)
		a.visible = false
		a.process_mode = Node.PROCESS_MODE_DISABLED
	await _frames(4)
	# 2. Runner speed > PlayerController.RUN_SPEED (3.6) and reaches standing player to grab.
	var aim_fwd: Vector3 = Vector3(NightRange.FACING.x, 0.0, NightRange.FACING.z).normalized()
	var runner: ZombieActor = _fight.spawn_at(_player.global_position + aim_fwd * 6.5, &"runner")
	if _threat_sabotage:
		runner.speed = 1.0
	if runner.speed <= PlayerController.RUN_SPEED:
		problems.append("runner speed %.2f is not faster than player run %.2f" % [runner.speed, PlayerController.RUN_SPEED])
	var saw_warn: bool = false
	var grabbed: bool = false
	var wait_t: float = 0.0
	while wait_t < 4.5:
		await get_tree().physics_frame
		wait_t += get_physics_process_delta_time()
		if runner.mode == ZombieActor.Mode.WARN and not saw_warn:
			saw_warn = true
			await _shot("th01_warn", true)
		if _fight.state.life_of(_fight.player_id) == FinaleState.Life.GRABBED:
			grabbed = true
			break
	if not saw_warn:
		problems.append("runner did not enter Mode.WARN before lunging")
	if not grabbed:
		problems.append("runner failed to grab standing player within 4.5 s (dist=%.2f mode=%d)" % [
				_range_distance(runner), runner.mode])
	else:
		await _shot("th02_runner_grab", true)
	if _fight.state.held_by(_fight.player_id) != 0:
		_fight.state.release(_fight.state.held_by(_fight.player_id))
	_yard.hit_figure(runner, FinaleState.PART_HEAD, runner.head_point(), Vector3.BACK, Vector3.FORWARD)
	_fight.state.survivors[_fight.player_id]["immune"] = 0.0
	await _seconds(0.3)
	# 3. Limb hit does NOT break WARN; chest/body hit DOES break WARN.
	var z_warn: ZombieActor = _fight.spawn_at(_player.global_position + aim_fwd * 2.0, &"common")
	await _frames(6)
	var warn_reached: bool = await _wait_for(func() -> bool: return z_warn.mode == ZombieActor.Mode.WARN, 2.0)
	if not warn_reached:
		problems.append("warn test zombie did not enter Mode.WARN (mode=%d)" % z_warn.mode)
	else:
		_yard.hit_figure(z_warn, FinaleState.PART_LIMB, z_warn.global_position + Vector3.UP * 0.5, Vector3.BACK, aim_fwd, 1.0, "LeftUpperLeg")
		if z_warn.mode != ZombieActor.Mode.WARN:
			problems.append("limb hit broke Mode.WARN (mode=%d)" % z_warn.mode)
		var broken_before: int = z_warn.lunges_broken
		_yard.hit_figure(z_warn, FinaleState.PART_BODY, z_warn.chest_point(), Vector3.BACK, aim_fwd, 1.0, "Chest")
		if z_warn.mode == ZombieActor.Mode.WARN or z_warn.lunges_broken <= broken_before:
			problems.append("chest hit did not break Mode.WARN (mode=%d, broken=%d)" % [z_warn.mode, z_warn.lunges_broken])
		await _shot("th03_warn_broken", true)
	_yard.hit_figure(z_warn, FinaleState.PART_HEAD, z_warn.head_point(), Vector3.BACK, aim_fwd)
	# 4. Tough kind takes 3 body shots (150 HP) via single FinaleState owner.
	var tough: ZombieActor = _fight.spawn_at(_player.global_position + aim_fwd * 5.0, &"tough")
	if _fight.state.zombie_health(tough.zombie_id) != _fight.config.tough_health:
		problems.append("tough HP in FinaleState is %d (expected %d)" % [_fight.state.zombie_health(tough.zombie_id), _fight.config.tough_health])
	var k1: bool = _yard.hit_figure(tough, FinaleState.PART_BODY, tough.chest_point(), Vector3.BACK, aim_fwd)
	var k2: bool = _yard.hit_figure(tough, FinaleState.PART_BODY, tough.chest_point(), Vector3.BACK, aim_fwd)
	var k3: bool = _yard.hit_figure(tough, FinaleState.PART_BODY, tough.chest_point(), Vector3.BACK, aim_fwd)
	if k1 or k2 or not k3:
		problems.append("tough zombie body kill pattern was %s/%s/%s (expected F/F/T)" % [k1, k2, k3])
	# 5. Behind-player alert fires when a zombie stands behind within 4 m.
	var alerts_before: int = _fight.behind_alerts
	var behind: ZombieActor = _fight.spawn_at(_player.global_position - aim_fwd * 3.0, &"common")
	await _seconds(0.4)
	if _fight.behind_alerts <= alerts_before:
		problems.append("behind alert did not trigger for zombie %.2f m behind" % _range_distance(behind))
	# 6. Anti-stuck progress check: shambler walking 8 m -> 2 s must move >= 0.5 m.
	var walker: ZombieActor = _fight.spawn_at(_player.global_position + aim_fwd * 10.0, &"common")
	var start_w: Vector3 = walker.global_position
	await _seconds(2.0)
	var moved_w: float = Vector2(walker.global_position.x - start_w.x, walker.global_position.z - start_w.z).length()
	if moved_w < 0.5:
		problems.append("hunting shambler moved only %.2f m in 2 s" % moved_w)
	await _shot("th04_streak_hud", true)
	# 7. Streak badge shows >= 2 and decays to 0 after streak_window_seconds.
	if _fight.best_streak < 2:
		problems.append("expected kill streak >= 2, got %d" % _fight.best_streak)
	print("THREAT_REPORT runner_speed=%.2f warn=%s grabbed=%s behind_alerts=%d walker_2s=%.2f m best_streak=%d" % [
			runner.speed, saw_warn, grabbed, _fight.behind_alerts, moved_w, _fight.best_streak])
	if problems.is_empty():
		print("THREAT_OK")
	else:
		print("THREAT_FAIL " + "; ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)


## --grab-test: verifies Stage F3 (locked gun, shake-free readability, friend rescue + immunity, solo death snow view & end card).
func _run_grab_test() -> void:
	DirAccess.make_dir_recursive_absolute(_autotest_dir)
	var problems: PackedStringArray = PackedStringArray()
	var old_shake: float = GameSettings.screen_shake()
	GameSettings.set_value(GameSettings.KEY_SHAKE, 0.0)
	await _seconds(1.0)
	if not start_range(true, false):
		GameSettings.set_value(GameSettings.KEY_SHAKE, old_shake)
		print("GRAB_FAIL could not start range")
		get_tree().quit(1)
		return
	_fight.up_at_once = 0
	_fight.grab_sabotage = _grab_sabotage
	await _seconds(NightGun.TAKE_SECONDS + 0.5)
	if not await _wait_for(_fight.ring_out, 4.0):
		problems.append("navigation map never became ready")
	# 1. Solo grab with camera shake disabled: gun locked, fear edge active, view pulled to holder's face.
	var aim_fwd: Vector3 = Vector3(NightRange.FACING.x, 0.0, NightRange.FACING.z).normalized()
	var right: Vector3 = aim_fwd.cross(Vector3.UP).normalized()
	var r1: ZombieActor = _fight.spawn_at(_player.global_position + aim_fwd * 2.4, &"runner")
	var grabbed1: bool = await _wait_for(_fight.is_player_grabbed, 4.5)
	var fired_while_held: bool = false
	var reloaded_while_held: bool = false
	var fear_now: float = 0.0
	var face_dot: float = -1.0
	var cam_off: float = 0.0
	if not grabbed1:
		problems.append("runner did not grab player (mode=%d dist=%.2f)" % [r1.mode, _range_distance(r1)])
	else:
		var rounds_before: int = _gun.rounds
		var can_fire_held: bool = _gun.can_fire()
		var fire_ret: bool = _gun.fire()
		primary_click()
		fired_while_held = can_fire_held or fire_ret or (_gun.rounds != rounds_before)
		reloaded_while_held = _gun.reload()
		if fired_while_held:
			problems.append("gun fired while grabbed (can_fire=%s fire=%s rounds=%d->%d)" % [can_fire_held, fire_ret, rounds_before, _gun.rounds])
		if reloaded_while_held:
			problems.append("gun reloaded while grabbed")
		await _seconds(0.45)
		fear_now = _fight.fear_level()
		var holder: ZombieActor = _fight.zombie_by_id(_fight.state.held_by(_fight.player_id))
		if holder != null:
			var to_face: Vector3 = (holder.head_point() - _player.eye_position()).normalized()
			face_dot = _player.view_direction().dot(to_face)
		var cam: Camera3D = _player.active_camera()
		cam_off = maxf(absf(cam.h_offset), absf(cam.v_offset))
		if fear_now < 0.30:
			problems.append("fear overlay too low while grabbed (%.2f)" % fear_now)
		if face_dot < 0.70:
			problems.append("view did not pull to holder face (dot=%.2f)" % face_dot)
		if cam_off >= 0.0005:
			problems.append("camera shook despite KEY_SHAKE=0 (offset=%.5f)" % cam_off)
		await _shot("g01_grabbed_face", true)
	# 2. Rescue by 1 SurvivorAI friend with pistol: shouts, frees player, unlocks gun, 1 s immunity holds.
	var spoke_flag: Dictionary = {"heard": false}
	_fight.spoke.connect(func(_who: String, _text: String) -> void: spoke_flag["heard"] = true)
	var freed_ok: bool = false
	var immune_after: float = 0.0
	if grabbed1:
		var friend_at: Vector3 = _player.global_position + right * 2.8 - aim_fwd * 1.4
		var ai: SurvivorAI = _fight.spawn_friend(SurvivorAI.Role.PISTOL, "Pavel", friend_at, 12)
		if ai == null:
			problems.append("could not spawn rescue friend")
		else:
			freed_ok = await _wait_for(func() -> bool:
				return not _fight.is_player_grabbed() and not _fight.is_player_dead(), 6.0)
			if not freed_ok:
				problems.append("friend failed to rescue grabbed player within 6.0 s")
			else:
				immune_after = float(_fight.state.survivors[_fight.player_id]["immune"])
				if _gun.locked:
					problems.append("gun stayed locked after rescue")
				if immune_after <= 0.0:
					problems.append("no grab immunity after rescue (%.2f)" % immune_after)
				if not bool(spoke_flag["heard"]):
					problems.append("friend did not speak during rescue")
				await _shot("g02_friend_rescue", true)
	# 3. Solo grab with no friend -> death, snow view, and range end card.
	_fight.clear_friends()
	GameSettings.set_value(GameSettings.KEY_SHAKE, old_shake)
	for z: ZombieActor in _fight.active_zombies():
		_fight.state.remove_zombie(z.zombie_id)
		z.die(Vector3.BACK, true)
		z.visible = false
		z.process_mode = Node.PROCESS_MODE_DISABLED
	_fight.state.survivors[_fight.player_id]["immune"] = 0.0
	await _frames(4)
	var r2: ZombieActor = _fight.spawn_at(_player.global_position + aim_fwd * 2.2, &"runner")
	var grabbed2: bool = await _wait_for(_fight.is_player_grabbed, 4.5)
	var died_ok: bool = false
	var end_ok: bool = false
	if not grabbed2:
		problems.append("second runner did not grab player (mode=%d)" % r2.mode)
	else:
		died_ok = await _wait_for(_fight.is_player_dead, 8.0)
		if not died_ok:
			problems.append("solo grab did not kill player within 8.0 s")
		else:
			await _seconds(0.7)
			await _shot("g03_death_snow", true)
			var wait_end: float = NightFight.DEATH_VIEW_SECONDS + _fight.config.death_fade_seconds + 2.5
			end_ok = await _wait_for(_fight_hud.is_end_shown, wait_end)
			if not end_ok:
				problems.append("range end card did not appear after death")
			else:
				await _seconds(0.9)
				await _shot("g04_end_card", true)
	print("GRAB_REPORT grabbed1=%s fired_held=%s fear=%.2f face_dot=%.2f cam_off=%.5f freed=%s immune=%.2f spoke=%s died=%s end=%s" % [
			grabbed1, fired_while_held, fear_now, face_dot, cam_off, freed_ok, immune_after, bool(spoke_flag["heard"]), died_ok, end_ok])
	if problems.is_empty():
		print("GRAB_OK")
	else:
		print("GRAB_FAIL " + "; ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)


## --evening-fight-test=<dir>: full end-to-end evening fight from unlocking the door through the ruined end card.
func _run_evening_fight_test() -> void:
	var t0: int = Time.get_ticks_msec()
	DirAccess.make_dir_recursive_absolute(_autotest_dir)
	var problems: PackedStringArray = PackedStringArray()
	await _seconds(0.8)
	_state.set_power(false)
	_yard.go_dark(_state.stove_lit)
	for key: String in BOARDS_ON:
		var b: NightBoards = _boards.get(key)
		if b != null:
			b.seal_instantly()
	_room.set_curtains_tucked("front_window", 1.0)
	_room.set_curtains_tucked("window", 1.0)
	if _police != null:
		_police.place_aftermath_ready(false)
	if _gun != null and not _gun.has_gun:
		_gun.take(_player.active_camera().global_transform * Transform3D(Basis.IDENTITY, NightGun.VIEW_LOWERED))
	_night.stage = NightTurn.Stage.CALL
	var unlocked: bool = unlock_door()
	await _seconds(1.0)
	if not unlocked or not _fight.running or not _fight.evening_mode:
		problems.append("evening fight did not start on unlock_door (unlocked=%s running=%s)" % [unlocked, _fight.running])
		print("EVENING_FIGHT_FAIL " + "; ".join(problems))
		get_tree().quit(1)
		return
	var axe_prop: PropBody = _props.get("axe")
	if axe_prop != null and axe_prop.visible:
		problems.append("room axe prop stayed visible after friends armed up")
	if _fight.friends.size() < 3:
		problems.append("expected 3 armed friends, got %d" % _fight.friends.size())
	if _gun.endless:
		problems.append("player gun should not be endless in evening fight")
	_player.place_at(_door_inside() + Vector3(0.0, 0.0, -1.2), Vector3.BACK)
	await _seconds(0.6)
	await _shot("ef01_door_open_friends", true)
	# Wait for navigation map readiness and step onto the porch.
	var nav_wait: float = 0.0
	while nav_wait < 4.0 and NavigationServer3D.map_get_iteration_id(_yard.arena.get_world_3d().navigation_map) == 0:
		await _seconds(0.1)
		nav_wait += 0.1
	var porch: Vector3 = _room.door_outside(1.15)
	_player.place_at(Vector3(porch.x, _yard.arena.ground_height(porch.x, porch.z, porch.y) + 0.02, porch.z), Vector3.BACK)
	var to_police_ok: bool = await _wait_for(func() -> bool:
		return _fight.evening_stage == NightFight.EveningStage.TO_POLICE and _fight.policeman_zombie == null, 3.0)
	if not to_police_ok:
		problems.append("exiting to porch did not enter TO_POLICE with fallen policeman waiting")
	if _fight_hud.evening_objective_text() != "Zachraň policistu":
		problems.append("expected objective 'Zachraň policistu', got '%s'" % _fight_hud.evening_objective_text())
	# Approach the fallen policeman so he rises as a zombie.
	var police_at: Vector3 = _police.policeman.global_position
	var approach_dir: Vector3 = Vector3(porch.x - police_at.x, 0.0, porch.z - police_at.z).normalized()
	var near_police: Vector3 = police_at + approach_dir * 4.0
	_player.place_at(Vector3(near_police.x, _yard.arena.ground_height(near_police.x, near_police.z, near_police.y) + 0.02, near_police.z), police_at - near_police)
	var rose_trigger_ok: bool = await _wait_for(func() -> bool:
		return _fight.policeman_zombie != null, 3.0)
	if not rose_trigger_ok:
		problems.append("approaching fallen policeman did not trigger him rising")
	if _fight_hud.evening_objective_text() != "Zabij policistu":
		problems.append("expected objective 'Zabij policistu', got '%s'" % _fight_hud.evening_objective_text())
	await _seconds(0.9)
	if _fight.policeman_zombie != null:
		_fight._turn_view_towards(_fight.policeman_zombie.head_point(), 1.0)
	await _shot("ef02_policeman_rises", true)
	# Wait for policeman to finish rising before shooting him.
	var police_ready: bool = await _wait_for(func() -> bool:
		return _fight.policeman_zombie != null and _fight.policeman_zombie.is_active(), 4.0)
	var kills_before: int = _fight.kills
	if police_ready:
		for _i: int in range(3):
			if _fight.policeman_zombie.is_active():
				_yard.hit_figure(_fight.policeman_zombie, FinaleState.PART_HEAD, _fight.policeman_zombie.head_point(), Vector3.UP, Vector3.FORWARD, 1.0, "Head")
	await _frames(4)
	if _fight.kills <= kills_before:
		problems.append("killing risen policeman did not increment kills (ready=%s)" % police_ready)
	# Move near patrol car (1.8 m back facing it for clean framing), take ammo pickups, trigger friend mag throw and side call.
	var car_door: Vector3 = _police.driver_door_point()
	var car_view: Vector3 = car_door + Vector3(0.0, 0.0, -1.8)
	_fight.set_grab_enabled(false)
	_player.place_at(Vector3(car_view.x, _yard.arena.ground_height(car_view.x, car_view.z, car_view.y) + 0.02, car_view.z), car_door - car_view)
	var spare_start: int = _gun.spare
	var got_p: bool = _fight.take_ammo("policeman")
	var got_c: bool = _fight.take_ammo("car")
	var spare_gain: int = _gun.spare - spare_start
	if not (got_p and got_c and spare_gain == NightFight.AMMO_PICKUP_ROUNDS * 2):
		problems.append("ammo pickups failed (policeman=%s car=%s gain=%d)" % [got_p, got_c, spare_gain])
	# Drain spare to trigger friend mag throw.
	_gun.rounds = 2
	_gun.spare = 0
	var threw_ok: bool = await _wait_for(func() -> bool: return _fight.friend_throws >= 1, 3.0)
	if not threw_ok:
		problems.append("friend did not throw spare magazine when player ran low")
	# Ensure a side call fires from a spawned horde zombie.
	_fight._maybe_side_call(_player.global_position + Vector3(10.0, 0.0, 2.0), "lane_east")
	await _seconds(0.3)
	await _shot("ef03_at_police_car", true)
	# Try patrol car starter -> OPEN_HOOD and cut-off crowd.
	var started_car: bool = _fight.try_start_car()
	if not started_car or _fight.evening_stage != NightFight.EveningStage.OPEN_HOOD or not _fight.cut_off_triggered:
		problems.append("patrol car starter did not trigger OPEN_HOOD/cut_off")
	_fight.spawn_at(_player.global_position + Vector3(-4.0, 0.0, 5.5), &"runner")
	for offs: Vector3 in [Vector3(-4.5, 0.0, 5.0), Vector3(4.5, 0.0, 5.5), Vector3(0.0, 0.0, 7.0)]:
		_fight.spawn_at(_player.global_position + offs, &"common")
	await _seconds(0.9)
	await _shot("ef04_last_stand_horde", true)
	_fight.set_grab_enabled(true)
	# Friend dies and rises as a zombie with neck wounds.
	var target_ai: SurvivorAI = _fight.friends[0] if not _fight.friends.is_empty() else null
	var rose_ok: bool = false
	if target_ai != null:
		var sid: int = target_ai.survivor_id
		var killer: ZombieActor = _fight.spawn_at(target_ai.controller.global_position + Vector3(0.9, 0.0, 0.0), &"common")
		if killer != null:
			_fight.state.survivors[sid]["immune"] = 0.0
			_fight.state.survivors[sid]["life"] = FinaleState.Life.ALIVE
			_fight.state.grab(killer.zombie_id, sid)
			for _b: int in range(4):
				if _fight.state.life_of(sid) == FinaleState.Life.GRABBED:
					_fight.state.step(_fight.config.bite_interval + 0.1)
			_fight.state.step(_fight.config.rise_seconds + 0.5)
			rose_ok = await _wait_for(func() -> bool: return _fight.risen_friends >= 1, 3.0)
	if not rose_ok:
		problems.append("fallen friend did not rise as a zombie")
	await _seconds(0.6)
	if target_ai != null and is_instance_valid(target_ai.controller):
		_fight._turn_view_towards(target_ai.controller.global_position + Vector3.UP * 0.4, 1.0)
	await _shot("ef05_friend_rising", true)
	# Clear remaining friends and trigger player death -> snow view -> end card + tune + ruined flag.
	_fight.clear_friends()
	for z: ZombieActor in _fight.active_zombies():
		_fight.state.release(z.zombie_id)
	_fight.state.survivors[_fight.player_id]["immune"] = 0.0
	var final_z: ZombieActor = _fight.spawn_at(_player.global_position + Vector3(0.0, 0.0, 2.0), &"runner")
	var died_ok: bool = false
	var end_ok: bool = false
	if final_z != null:
		await _wait_for(func() -> bool: return is_instance_valid(final_z) and final_z.is_active(), 1.0)
		_fight.state.survivors[_fight.player_id]["immune"] = 0.0
		_fight.state.grab(final_z.zombie_id, _fight.player_id)
		for _b: int in range(6):
			if _fight.is_player_grabbed():
				_fight.state.step(_fight.config.bite_interval + 0.1)
		died_ok = _fight.is_player_dead()
	if not died_ok:
		problems.append("player did not die in final grab")
	else:
		await _seconds(0.7)
		await _shot("ef06_death_snow", true)
		var wait_end: float = NightFight.DEATH_VIEW_SECONDS + NightFight.EVENING_DEATH_FADE_SEC + NightFight.EVENING_DEATH_HOLD_BLACK_SEC + 2.0
		end_ok = await _wait_for(_fight.is_evening_death_finished, wait_end)
		if not end_ok:
			problems.append("evening death fade did not finish")
		else:
			if _fight_hud.is_end_shown():
				problems.append("evening death should fade to menu instead of showing an end card")
			if not EveningStart.ruined:
				problems.append("EveningStart.ruined was not set on evening death")
	var secs: int = roundi(float(Time.get_ticks_msec() - t0) / 1000.0)
	print("EVENING_FIGHT_REPORT unlocked=%s to_police=%s kills=%d spare_gain=%d threw=%s side_calls=%d starter=%s risen=%d died=%s end=%s ruined=%s tune=%s" % [
			unlocked, to_police_ok, _fight.kills, spare_gain, threw_ok, _fight.side_calls, started_car, _fight.risen_friends, died_ok, end_ok, EveningStart.ruined, _fight.end_tune_playing()])
	if problems.is_empty():
		print("FINALE_OK in %d s" % secs)
		print("EVENING_FIGHT_OK")
	else:
		print("EVENING_FIGHT_FAIL " + "; ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)


## --range-test with --range-crowd=N: N of the dead up at once on the range, then the frame rate over six seconds
## (no pictures, no shooting). A measurement, not a check: it only fails when the crowd does not come.
func _measure_range_crowd() -> void:
	_range.bodies = _range_crowd + 2
	_range.up_at_once = _range_crowd
	_range.send_gap = 0.25
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	await _seconds(1.0)
	print("RANGE_CROWD inside the room: %s; adapter %s" % [await _frame_report(3.0), RenderingServer.get_video_adapter_name()])
	if not start_range(false, false, _range_crowd, false):
		print("RANGE_CROWD_FAIL the range did not start")
		get_tree().quit(1)
		return
	var waited: float = 0.0
	while _range.up().size() < _range_crowd and waited < 90.0:
		await _seconds(0.5)
		waited += 0.5
	await _seconds(2.0)
	var up_now: int = _range.up().size()
	print("RANGE_CROWD wanted %d, up %d after %.1f s: %s; window %s" % [_range_crowd, up_now, waited, await _frame_report(6.0),
			get_window().size])
	# The tests run on the highest quality; the same crowd on each of the menu's presets.
	for preset: QualitySettings.Preset in [QualitySettings.Preset.SAVER, QualitySettings.Preset.LOW, QualitySettings.Preset.MEDIUM,
			QualitySettings.Preset.HIGH]:
		QualitySettings.apply(preset, _world, _room.environment)
		await _seconds(1.0)
		print("RANGE_CROWD quality %s, up %d: %s" % [QualitySettings.label(preset), _range.up().size(),
				(await _frame_report(3.0)).get_slice(";", 0)])
	get_tree().quit(0 if up_now >= _range_crowd - 2 else 1)


## The frame rate over `seconds` and where a frame's time goes (the screen's own beat must be off).
func _frame_report(seconds: float) -> String:
	var frames: int = 0
	var worst: int = 0
	var script_ms: float = 0.0
	var physics_ms: float = 0.0
	var cpu_ms: float = 0.0
	var gpu_ms: float = 0.0
	var view: RID = get_viewport().get_viewport_rid()
	var began: int = Time.get_ticks_usec()
	var last: int = began
	while Time.get_ticks_usec() - began < int(seconds * 1000000.0):
		await get_tree().process_frame
		var now: int = Time.get_ticks_usec()
		worst = maxi(worst, now - last)
		last = now
		frames += 1
		script_ms += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		physics_ms += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		cpu_ms += RenderingServer.viewport_get_measured_render_time_cpu(view) + RenderingServer.get_frame_setup_time_cpu()
		gpu_ms += RenderingServer.viewport_get_measured_render_time_gpu(view)
	var count: float = maxf(float(frames), 1.0)
	return "%.1f frames a second (%.1f ms), worst %.1f ms; process %.1f ms, physics %.1f ms, render cpu %.1f ms, gpu %.1f ms; %d draw calls, %d objects, %d thousand primitives" % [
			count / (float(last - began) / 1000000.0), float(last - began) / 1000.0 / count, float(worst) / 1000.0,
			script_ms / count, physics_ms / count, cpu_ms / count, gpu_ms / count,
			int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0)]


func _nearest_range_body() -> ZombieActor:
	var best: ZombieActor = null
	for actor: ZombieActor in _range.up():
		if best == null or _range_distance(actor) < _range_distance(best):
			best = actor
	return best


## Where the range's bodies are and what they do, for the test's report.
func _range_places() -> String:
	var out: PackedStringArray = PackedStringArray()
	for actor: ZombieActor in _range.up():
		out.append("(%.1f, %.1f, %.1f) mode %d speed %.2f lure %s" % [actor.global_position.x, actor.global_position.y, actor.global_position.z,
				actor.mode, actor.speed, "none" if actor.lure == Vector3.INF else "%.1f m" % actor.lure.distance_to(actor.global_position)])
	return "; ".join(out)


func _range_distance(actor: ZombieActor) -> float:
	if actor == null:
		return INF
	return Vector2(actor.global_position.x - _player.global_position.x, actor.global_position.z - _player.global_position.z).length()


## --night-props-test: what the end of the evening needs stands in the room; with pictures.
func _run_night_props_test() -> void:
	DirAccess.make_dir_recursive_absolute(_autotest_dir)
	var problems: PackedStringArray = PackedStringArray()
	await _seconds(1.0)
	press_wall_switch(true)
	await _seconds(1.0)
	var to_room: Vector3 = Vector3.BACK
	# 1. Grandpa's crate stands right of the games shelf, blocked by the leaning boards, with no crowbar.
	var crate: Dictionary = _room.fixture_box("crate")
	if crate.is_empty() or _room.fixture("crate") == null or _room.fixture("crate_lid") == null:
		problems.append("the crate or its lid is missing")
	else:
		var middle: Vector3 = (crate["transform"] as Transform3D).origin
		if middle.x < 1.2 or middle.x > 2.6 or middle.z > -3.0:
			problems.append("the crate is not right of the games shelf (%.2f, %.2f)" % [middle.x, middle.z])
	if _props.has("crowbar"):
		problems.append("the crowbar should be removed")
	# 2. The boards lean directly in front of the crate and block access until cleared.
	var boards: Dictionary = _room.fixture_box("board_0")
	if boards.is_empty() or _room.fixture("board_%d" % (LEANING_BOARDS - 1)) == null:
		problems.append("the boards are missing")
	else:
		var at: Vector3 = (boards["transform"] as Transform3D).origin
		var board_size: Vector3 = boards["size"]
		if at.x < 1.2 or at.x > 2.4 or at.z > -2.8:
			problems.append("the boards are not in front of the crate right of the shelf (%.2f, %.2f)" % [at.x, at.z])
		var board_hit: Dictionary = _room.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
				at + to_room * 1.5, at, ClubhouseRoom.PHYSICS_WORLD))
		if board_hit.is_empty() or absf((board_hit["position"] as Vector3).z - (at.z + board_size.z * 0.5)) > 0.02:
			problems.append("the boards are not solid where they stand")
		await _stand_and_look(at + Vector3(0.0, 0.38, 0.0), Vector3(0.15, 0.0, 1.0), 2.1)
		await _shot("k03_boards")
	if not crate.is_empty():
		_hide_all_leaning_boards()
		var middle2: Vector3 = (crate["transform"] as Transform3D).origin
		var crate_size2: Vector3 = crate["size"]
		await _stand_and_look(middle2 + Vector3(0.0, -0.06, crate_size2.z * 0.5), to_room, 1.3)
		await _frames(3)
		var said: String = _prompt_text(_options(_player))
		if said != CRATE_NOTE:
			problems.append("the uncovered crate says '%s'" % said)
		await _shot("k01_crate", true)
	# 4. The hammer and the nails lie in the chest's top drawer.
	var offered: String = await _aim_control(InteractZone.KIND_DRAWER, "0", 1.0, problems)
	if not offered.begins_with("Otevřít"):
		problems.append("the top drawer offers '%s'" % offered)
	_act(_player, VERB_INTERACT)
	await _seconds(0.8)
	var drawer: Vector3 = _room.devices.part_transform("drawer_0").origin
	_player.look_at_point(drawer + Vector3(0.0, 0.03, -0.25))
	await _frames(3)
	await _shot("k04_top_drawer")
	print("NIGHT_PROPS_OK" if problems.is_empty() else "NIGHT_PROPS_FAIL %s" % "; ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)


## The floor point just inside the door, where a friend comes in.
func _door_inside() -> Vector3:
	return _room.door_inside(FriendWalk.DOOR_DEPTH)


func _play_door(sound: StringName) -> void:
	if _door_sound != null:
		_door_sound.stream = DOOR_SOUNDS[sound]
		_door_sound.play()


func _on_friend_knocked(friend: int) -> void:
	if friend < 0 or friend >= _friend_order.size():
		return
	_play_door(&"door_knock")
	(_arrival_log["knock_s"] as Array).append(snappedf(_evening.clock, 0.01))
	_entries.append({"participant": _friend_order[friend], "phase": &"knocked", "left": KNOCK_TO_OPEN_SEC})


## After a knock: the door opens; once it is open far enough the friend steps in from the porch, greets
## and sets off. The door shuts when nobody is in its way any more.
func _tick_entries(delta: float) -> void:
	for index: int in range(_entries.size() - 1, -1, -1):
		var entry: Dictionary = _entries[index]
		entry["left"] = float(entry["left"]) - delta
		var phase: StringName = entry["phase"]
		if phase == &"knocked":
			if float(entry["left"]) <= 0.0:
				entry["phase"] = &"waiting"
		elif phase == &"waiting":
			if _room.get_door_open() >= ENTER_AT_OPEN:
				_friend_comes_in(int(entry["participant"]))
				entry["phase"] = &"walking"
				entry["left"] = DOOR_SHUT_LATEST_SEC
		elif float(entry["left"]) <= 0.0 or _clear_of_door(_participants[int(entry["participant"])]):
			_entries.remove_at(index)
	_tick_door(delta)


## A friend who came in is out of the leaf's way: inside, and farther from the hinge than the leaf reaches.
func _clear_of_door(friend: PlayerController) -> bool:
	var hinge: Vector3 = _room.door_hinge()
	var flat: Vector3 = Vector3(friend.global_position.x - hinge.x, 0.0, friend.global_position.z - hinge.z)
	var outward: Vector3 = _room.door_outside(1.0) - _room.door_outside(0.0)
	return flat.length() > _room.door_width() + DOOR_CLEAR_MARGIN and (friend.global_position - _room.door_outside(0.0)).dot(outward) < 0.0


## The door swings open while somebody waits at it or walks in, or while opened by the player; it creaks as
## it starts to open and thuds as it shuts.
func _tick_door(delta: float) -> void:
	var entry_open: bool = false
	for entry: Dictionary in _entries:
		entry_open = entry_open or entry["phase"] != &"knocked"
	var want_open: bool = _door_user_open or entry_open
	var before: float = _room.get_door_open()
	var now: float = move_toward(before, 1.0 if want_open else 0.0, delta / DOOR_SWING_SEC)
	if now != before:
		if before == 0.0:
			_play_door(&"door_open")
			_arrival_log["door_opens"] = int(_arrival_log["door_opens"]) + 1
		_room.set_door_open(now)
		_arrival_log["door_most"] = maxf(float(_arrival_log["door_most"]), now)
		_arrival_log["leaf_most_deg"] = maxf(float(_arrival_log["leaf_most_deg"]), _room.door_leaf_angle_deg())
		var door_zone: InteractZone = _night_zones.get("door")
		if door_zone != null:
			door_zone.transform = _room.door_leaf_delta() * _door_zone_rest
		if now == 0.0:
			_play_door(&"door_close")
			_arrival_log["door_shuts"] = int(_arrival_log["door_shuts"]) + 1
	var passable: bool = _yard != null and _yard.has_arena() and _room.get_door_open() >= 0.55
	if passable:
		_room.set_doorway_solid(false)
	elif not _player_in_doorway():
		_room.set_doorway_solid(true)


func _friend_comes_in(participant: int) -> void:
	var friend: PlayerController = _participants[participant]
	var seat_id: String = _free_seat_for(participant)
	var door: Vector3 = _door_inside()
	var porch: Vector3 = _room.door_outside(FriendWalk.PORCH_WAIT)
	var path: PackedVector3Array = FriendWalk.path_to_seat(door, _room.table_center(), _room.seat_transform(seat_id)) \
			if not seat_id.is_empty() else PackedVector3Array([door + Vector3(0.0, 0.0, -0.8)])
	path.insert(0, door)
	friend.process_mode = Node.PROCESS_MODE_INHERIT
	friend.visible = true
	friend.collision_layer = ClubhouseRoom.PHYSICS_PLAYER
	friend.collision_mask = friend.world_mask
	friend.place_at(porch, door - porch)
	var outward: Vector3 = _room.door_outside(1.0) - _room.door_outside(0.0)
	(_arrival_log["came_from_m"] as Array).append(snappedf((friend.global_position - _room.door_outside(0.0)).dot(outward), 0.01))
	(_arrival_log["door_at_entry"] as Array).append(snappedf(_room.get_door_open(), 0.01))
	_outside.erase(participant)
	var live_browse: bool = _autotest_dir.is_empty() and _card_table != null and not _card_table.box_on_table() \
			and (_night == null or not _night.is_running())
	if live_browse:
		var friend_idx: int = maxi(_friend_order.find(participant), 0)
		var spot_idx: int = friend_idx % FRIEND_HANGOUT_SPOTS.size()
		var spot: Dictionary = FRIEND_HANGOUT_SPOTS[spot_idx]
		var browse_path: PackedVector3Array = FriendWalk.path_to_point(door, _room.table_center(), spot["pos"])
		browse_path.insert(0, door)
		_seat_goal.erase(participant)
		_friend_spot_idx[participant] = spot_idx
		_friend_look[participant] = spot["look"]
		_friend_hangout_left[participant] = _life_rng.randf_range(7.0, 11.5)
		_walks[participant] = FriendWalk.new(friend, browse_path)
	else:
		_seat_goal[participant] = seat_id
		_walks[participant] = FriendWalk.new(friend, path)
	var greeting: String = _evening.greeting(_state.fire_level())
	_say_evening_line(participant, greeting, GREETING_SEC)
	(_arrival_log["greetings"] as Array).append(greeting)
	_intro_due[participant] = GREETING_SEC + INTRO_AFTER_GREETING_SEC


## The seat a friend coming in walks to: the one it likes, unless somebody sits there or walks there
## already; then the first free one. "" when there is none.
func _free_seat_for(participant: int) -> String:
	var wanted: Array[String] = [_seat_wish.get(participant, "")]
	for seat_id: String in _room.seat_ids():
		wanted.append(seat_id)
	for seat_id: String in wanted:
		if not seat_id.is_empty() and _state.seat_is_free(seat_id) and not _seat_goal.values().has(seat_id):
			return seat_id
	return ""


## One physics step of every friend on its way. A friend at its chair sits down; when somebody has
## taken that chair meanwhile, the friend walks on to another one.
func _tick_walks(delta: float) -> void:
	# Who is on foot in the room, for giving way: the players go first, then the friends in their order.
	var on_foot: Array[PlayerController] = []
	var first: Array[PlayerController] = []
	for participant: int in _participants:
		var somebody: PlayerController = _participants[participant]
		if friends_give_way and somebody.visible and _state.seat_of(participant).is_empty() and not _outside.has(participant):
			on_foot.append(somebody)
			if not _friend_order.has(participant):
				first.append(somebody)
	for participant: int in _friend_order:
		if not _walks.has(participant):
			continue
		_walks[participant].others = on_foot
		_walks[participant].goes_first = first.duplicate()
		first.append(_walks[participant].body)
	for participant: int in _walks.keys():
		var walk: FriendWalk = _walks[participant]
		if not walk.step(delta):
			continue
		walk_gave_way += walk.gave_way
		walk_nearest = minf(walk_nearest, walk.nearest_other)
		if not _seat_goal.has(participant):
			# Reached an indoor hangout or crisis lookout spot: stay standing and face the spot's point of interest.
			_walks.erase(participant)
			continue
		var seat_id: String = _seat_goal.get(participant, "")
		if seat_id.is_empty() or not _state.seat_is_free(seat_id):
			_seat_goal.erase(participant)
			var other: String = _free_seat_for(participant)
			if other.is_empty():
				_walks.erase(participant)
				continue
			_seat_goal[participant] = other
			var again: FriendWalk = FriendWalk.new(walk.body, FriendWalk.path_to_seat(walk.body.global_position, _room.table_center(), _room.seat_transform(other)))
			again.rescues = walk.rescues
			again.seconds = walk.seconds
			_walks[participant] = again
			continue
		_walks.erase(participant)
		_seat_goal.erase(participant)
		_friend_hangout_left.erase(participant)
		_friend_look.erase(participant)
		_arrival_log["rescues"] = int(_arrival_log["rescues"]) + walk.rescues
		(_arrival_log["walk_s"] as Dictionary)[participant] = snappedf(walk.seconds, 0.01)
		(_arrival_log["seats"] as Dictionary)[participant] = seat_id
		_state.request_sit(participant, seat_id)
		if _outside.is_empty() and _walks.is_empty() and _all_friends_seated():
			_all_seated_left = ALL_SEATED_DELAY_SEC


func _send_friend_to_spot(participant: int, pos: Vector3, look_at_pt: Vector3) -> void:
	var friend: PlayerController = _participants.get(participant, null)
	if friend == null or _outside.has(participant) or not friend.visible:
		return
	var prev_seat: String = _state.seat_of(participant)
	if not prev_seat.is_empty():
		_state.request_stand(participant)
		# Guarantee the standing point is cleanly behind the chair (outside the table/chair collision radius)
		# so nobody ever spawns inside a chair or cuts across the table.
		var tc: Vector3 = _room.table_center()
		var flat_r: float = Vector2(friend.global_position.x - tc.x, friend.global_position.z - tc.z).length()
		if flat_r < FriendWalk.TABLE_CLEAR_RADIUS + 0.08:
			var seat_xf: Transform3D = _room.seat_transform(prev_seat)
			var inward: Vector3 = Vector3(seat_xf.basis.z.x, 0.0, seat_xf.basis.z.z).normalized()
			var behind: Vector3 = seat_xf.origin - inward * (FriendWalk.STAND_BACK + 0.06)
			friend.place_at(Vector3(behind.x, 0.0, behind.z), inward)
	_seat_goal.erase(participant)
	_friend_look[participant] = look_at_pt
	var path: PackedVector3Array = FriendWalk.path_to_point(friend.global_position, _room.table_center(), pos)
	_walks[participant] = FriendWalk.new(friend, path)


func _send_friend_to_seat(participant: int) -> void:
	var friend: PlayerController = _participants.get(participant, null)
	if friend == null or _outside.has(participant) or not friend.visible:
		return
	if not _state.seat_of(participant).is_empty():
		return
	var seat_id: String = _free_seat_for(participant)
	if seat_id.is_empty():
		return
	_friend_hangout_left.erase(participant)
	_friend_look.erase(participant)
	_seat_goal[participant] = seat_id
	var path: PackedVector3Array = FriendWalk.path_to_seat(friend.global_position, _room.table_center(), _room.seat_transform(seat_id))
	_walks[participant] = FriendWalk.new(friend, path)


func _rally_friends_to_seats() -> void:
	if _night != null and _night.is_running():
		return
	# One after another, not all in one step (play test with Eda, F12b).
	var wait: float = 0.0
	for pid: int in _friend_order:
		if _outside.has(pid):
			continue
		if _state.seat_of(pid).is_empty() and not _seat_goal.has(pid) and not _rally_due.has(pid):
			_rally_due[pid] = wait
			wait += RALLY_STEP_SEC


func _tick_rally(delta: float) -> void:
	for pid: int in _rally_due.keys():
		_rally_due[pid] -= delta
		if _rally_due[pid] > 0.0:
			continue
		_rally_due.erase(pid)
		if (_night == null or not _night.is_running()) and not _outside.has(pid) and _state.seat_of(pid).is_empty() and not _seat_goal.has(pid):
			_send_friend_to_seat(pid)


func _direct_friends_for_crisis(stage: NightTurn.Stage) -> void:
	if _fight != null and _fight.running:
		return
	_friend_hangout_left.clear()
	_stretch_due = -1.0
	var spots: Array = FRIEND_CRISIS_SPOTS.get(int(stage), [])
	if spots.is_empty():
		return
	var is_blackout: bool = stage == NightTurn.Stage.DARK
	for idx: int in range(_friend_order.size()):
		var pid: int = _friend_order[idx]
		if _outside.has(pid):
			continue
		var spot: Dictionary = spots[idx % spots.size()]
		# Stagger stand-up & crisis movement so friends react naturally one by one instead of snapping in unison.
		var delay: float = (0.55 + float(idx) * 0.90 + _life_rng.randf_range(0.0, 0.25)) if is_blackout \
				else (0.15 + float(idx) * 0.35 + _life_rng.randf_range(0.0, 0.25))
		_friend_pending_move[pid] = {"delay": delay, "pos": spot["pos"], "look": spot["look"]}
		_friend_look[pid] = spot["look"]
		_friend_crisis_left[pid] = delay + _life_rng.randf_range(6.5, 11.5)


func _clear_indoor_friend_life() -> void:
	_walks.clear()
	_rally_due.clear()
	_seat_goal.clear()
	_friend_look.clear()
	_friend_hangout_left.clear()
	_friend_crisis_left.clear()
	_friend_pending_move.clear()
	_stretch_due = -1.0


func _tick_friend_life(delta: float) -> void:
	if _fight != null and _fight.running:
		return
	if _range != null and _range.running:
		return
	var night_dark: bool = _night != null and _night.is_dark()
	if not night_dark and _autotest_dir.is_empty():
		var box_ready: bool = _card_table != null and _card_table.box_on_table()
		if box_ready and not _box_rallied:
			_box_rallied = true
			_rally_friends_to_seats()
		elif not box_ready:
			_box_rallied = false
		if _stretch_due >= 0.0:
			_stretch_due -= delta
			if _stretch_due < 0.0 and _state.seat_of(_me).is_empty() and _card_rules == null:
				var seated_friends: Array[int] = []
				for pid: int in _friend_order:
					if not _outside.has(pid) and not _state.seat_of(pid).is_empty():
						seated_friends.append(pid)
				if not seated_friends.is_empty():
					var pick: int = seated_friends[_life_rng.randi_range(0, seated_friends.size() - 1)]
					var spot_i: int = _life_rng.randi_range(0, FRIEND_HANGOUT_SPOTS.size() - 1)
					var spot: Dictionary = FRIEND_HANGOUT_SPOTS[spot_i]
					_friend_spot_idx[pick] = spot_i
					_friend_hangout_left[pick] = _life_rng.randf_range(10.0, 16.0)
					_send_friend_to_spot(pick, spot["pos"], spot["look"])
		for pid: int in _friend_hangout_left.keys():
			if _walks.has(pid):
				continue
			_friend_hangout_left[pid] = float(_friend_hangout_left[pid]) - delta
			if float(_friend_hangout_left[pid]) <= 0.0:
				_friend_hangout_left.erase(pid)
				if _card_rules == null:
					_send_friend_to_seat(pid)
	elif night_dark:
		# Execute staggered stand-up / crisis relocation moves once each friend's human reaction delay elapses.
		for pid: int in _friend_pending_move.keys():
			var entry: Dictionary = _friend_pending_move[pid]
			var rem: float = float(entry["delay"]) - delta
			if rem <= 0.0:
				_friend_pending_move.erase(pid)
				_send_friend_to_spot(pid, entry["pos"], entry["look"])
			else:
				entry["delay"] = rem
				# While still seated in the dark waiting to react, glance naturally toward the disturbance.
				var seated_f: PlayerController = _participants.get(pid, null)
				if seated_f != null and seated_f.mode == PlayerController.Mode.SEATED:
					var to_l: Vector3 = (entry["look"] as Vector3) - seated_f.eye_position()
					if to_l.length() > 0.1:
						var wanted_yaw: float = atan2(-to_l.x, -to_l.z)
						var rel: float = wrapf(wanted_yaw - seated_f.rotation.y, -PI, PI)
						seated_f.add_look(clampf(rel * 0.25, -2.0 * delta, 2.0 * delta), 0.0)
		# Nervous shifting between nearby spots while the crisis unfolds indoors.
		for pid: int in _friend_crisis_left.keys():
			if _walks.has(pid) or _friend_pending_move.has(pid):
				continue
			_friend_crisis_left[pid] = float(_friend_crisis_left[pid]) - delta
			if float(_friend_crisis_left[pid]) <= 0.0:
				_friend_crisis_left[pid] = _life_rng.randf_range(7.0, 12.0)
				var spots: Array = FRIEND_CRISIS_SPOTS.get(int(_night.stage), [])
				if spots.size() >= 2:
					var alt: Dictionary = spots[_life_rng.randi_range(0, spots.size() - 1)]
					var jitter: Vector3 = Vector3(_life_rng.randf_range(-0.28, 0.28), 0.0, _life_rng.randf_range(-0.28, 0.28))
					var dest: Vector3 = alt["pos"] + jitter
					var clear_of_others: bool = true
					for other_pid: int in _friend_order:
						var other: PlayerController = _participants.get(other_pid, null)
						if other_pid != pid and other != null and other.global_position.distance_to(dest) < 0.85:
							clear_of_others = false
							break
					if clear_of_others and (_player == null or _player.global_position.distance_to(dest) > 0.95):
						_send_friend_to_spot(pid, dest, alt["look"])
	# Smoothly turn standing friends toward their focus point so nobody stares blankly into walls.
	for pid: int in _friend_look:
		if _walks.has(pid) or _outside.has(pid) or not _state.seat_of(pid).is_empty():
			continue
		var friend: PlayerController = _participants.get(pid, null)
		if friend == null or not friend.visible:
			continue
		var look_pt: Vector3 = _friend_look[pid]
		var to: Vector3 = Vector3(look_pt.x - friend.global_position.x, 0.0, look_pt.z - friend.global_position.z)
		if to.length() > 0.1:
			var wanted: float = atan2(-to.x, -to.z)
			var off: float = wrapf(wanted - friend.rotation.y, -PI, PI)
			friend.add_look(clampf(off, -3.6 * delta, 3.6 * delta), 0.0)


func _all_friends_seated() -> bool:
	for participant: int in (_participants.keys() if _net != null else _friend_order):
		if _state.seat_of(participant).is_empty():
			return false
	return true


## A friend says something outside the card game (a greeting): the subtitle shows it for `seconds`.
func _say_evening_line(participant: int, text: String, seconds: float) -> void:
	var friend: PlayerController = _participants.get(participant)
	var index: int = _friend_order.find(participant)
	if friend == null or index < 0 or text.is_empty():
		return
	_evening_line = {"name": friend.appearance.display_name, "color": FRIEND_COLORS[index % FRIEND_COLORS.size()], "text": text, "left": seconds}


## The evening's clock, the friends coming in, the "everybody here" line, the objective line.
func _tick_evening(delta: float) -> void:
	if _evening != null:
		_evening.tick(delta, _state.stove_lit and _card_table.box_on_table())
		_tick_entries(delta)
		if _all_seated_left >= 0.0:
			_all_seated_left -= delta
			if _all_seated_left < 0.0:
				var line: String = _evening.all_seated_line()
				_arrival_log["all_seated_line"] = line
				_say_evening_line(_friend_order[0], line, GREETING_SEC)
	_tick_door(delta)
	_tick_reactions(delta)
	_tick_introductions(delta)
	if not _evening_line.is_empty():
		_evening_line["left"] = float(_evening_line["left"]) - delta
		if float(_evening_line["left"]) <= 0.0:
			_evening_line = {}
	if _card_rules != null:
		_objectives_over = true
	var hud_hidden: bool = _menu.visible or _phone.is_up()
	var in_range: bool = (_range != null and _range.running) or (_fight != null and _fight.running and not _fight.evening_mode)
	var in_evening_fight: bool = _fight != null and _fight.running and _fight.evening_mode
	var urgent: bool = (_night != null and _night.is_running()) or in_evening_fight
	var text: String = ""
	var allow_done: bool = not in_range
	if in_evening_fight:
		var fight_done_view: bool = _fight.is_escaping() or _fight.is_player_dead()
		if fight_done_view and _phone.is_up() and not _menu.visible:
			_phone_down()           # nobody reads messages any more
		hud_hidden = hud_hidden or fight_done_view
		text = _fight.current_objective()
		allow_done = not fight_done_view
	elif not in_range:
		if _evening != null and not _objectives_over:
			text = _evening.objective(_state.stove_lit, _card_table.box_on_table(), _all_friends_seated(), false)
			if _net != null and _state.stove_lit and _card_table.box_on_table() and not _all_friends_seated():
				text = OBJECTIVE_TOGETHER
		if urgent:
			text = _night.objective()
	_objective_hud.sync(text, hud_hidden, urgent, allow_done)


func _physics_process(delta: float) -> void:
	for participant: int in _name_tags:
		var fallen: bool = _fight.running and (_fight.is_escaping() or _fight.state.life_of(participant) == FinaleState.Life.DEAD)
		_name_tags[participant].seen_from(_player.eye_position(), _player.view_direction(), fallen or _player.is_focused(), delta)
	if not _rally_due.is_empty():
		_tick_rally(delta)
	if not _walks.is_empty():
		_tick_walks(delta)
	_tick_friend_life(delta)


## The lid came off: the game is laid out only when all friends sit (otherwise the lid goes back on).
func _on_open_requested() -> bool:
	if not _all_friends_seated():
		if _net == null or _card_table.asked_by == _me:
			_show_notice(NOT_SEATED_NOTICE if _net == null else NOT_ALL_SEATED_NOTICE)
		return false
	return _state.request_open_table_game(_card_table.asked_by, CARD_BOX_ID)


func _build_card_table() -> void:
	_card_table = CardTable.new()
	_card_table.name = "CardTable"
	_world.add_child(_card_table)
	_card_table.set_box(_props.get(CARD_BOX_ID))
	_card_table.my_id = _me
	_card_table.asked_by = _me
	_state.prop_busy = func(prop_id: String) -> bool: return prop_id == CARD_BOX_ID and _card_table.owns_box()
	_card_table.open_requested.connect(func() -> void: _on_open_requested())
	_card_table.open_refused.connect(func() -> void: _show_notice(NOT_ALL_SEATED_NOTICE))
	_card_table.pack_requested.connect(func() -> void: _state.request_pack_table_game(_card_table.asked_by))
	_state.table_game_opened.connect(_on_table_game_opened)
	_state.table_game_packed.connect(_on_table_game_packed)
	_card_table.prepare(_room.table_center(), CardEdition.load_edition())


func _build_hud() -> void:
	_crosshair = Panel.new()
	var dot: StyleBoxFlat = StyleBoxFlat.new()
	dot.bg_color = Color(1.0, 1.0, 1.0, 0.85)
	dot.set_corner_radius_all(3)
	_crosshair.add_theme_stylebox_override("panel", dot)
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.size = Vector2(6.0, 6.0)
	_crosshair.position = -_crosshair.size * 0.5
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_crosshair)

	_hit_marker = HitMarker.new()
	_hit_marker.name = "HitMarker"
	add_child(_hit_marker)

	_prompt = _make_label(20)
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_prompt.offset_bottom = PROMPT_BOTTOM
	add_child(_prompt)

	_subtitle = _make_talk_row(22, "")
	add_child(_subtitle)
	_build_reactions_row()

	_objective_hud = ObjectiveHud.new()
	_objective_hud.name = "ObjectiveHud"
	add_child(_objective_hud)
	_objective = _objective_hud.title_label()

	_hint = _make_label(15)
	_hint.text = "WASD chůze · Shift běh · Mezerník skok · V pohled · Tab mobil · Esc nabídka"
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_bottom = -24.0
	add_child(_hint)

	_menu = Control.new()
	_menu.theme = UiKit.theme()
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.visible = false
	add_child(_menu)
	_menu.add_child(UiKit.blur_backdrop(0.42))
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.add_child(center)
	_menu_panel = PanelContainer.new()
	_menu_panel.add_theme_stylebox_override("panel", UiKit.panel_style())
	center.add_child(_menu_panel)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	column.custom_minimum_size.x = 380.0
	_menu_panel.add_child(column)
	var title: Label = Label.new()
	title.text = "Klubovna"
	title.add_theme_font_size_override("font_size", 32)
	column.add_child(title)
	var title_gap: Control = Control.new()
	title_gap.custom_minimum_size.y = 6.0
	column.add_child(title_gap)
	_resume_button = UiKit.button("Pokračovat", func() -> void: _set_menu_open(false), true)
	column.add_child(_resume_button)
	_grab_toggle_button = UiKit.button("Chycení mrtvými: Zapnuto", func() -> void:
		if _fight != null:
			_fight.set_grab_enabled(not _fight.grab_enabled)
			_update_grab_toggle_label())
	_grab_toggle_button.visible = false
	column.add_child(_grab_toggle_button)
	column.add_child(UiKit.button("Nastavení", func() -> void: _show_settings(true)))
	if not Net.is_on():
		column.add_child(UiKit.button("Upravit postavu", func() -> void: App.go_to(App.CREATOR_SCENE)))
	column.add_child(UiKit.button("Hlavní nabídka", _to_menu))
	column.add_child(UiKit.button("Ukončit hru", App.quit_game))
	_settings = SettingsPanel.new()
	_settings.visible = false
	_settings.closed.connect(func() -> void: _show_settings(false))
	_settings.quality_changed.connect(_on_quality_changed)
	center.add_child(_settings)


func _make_label(font_size: int) -> Label:
	var label: Label = Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## The quick reactions (play test with Eda, F10e: the row was hard to see): on a dark plate, the friend's name, then
## each reaction with its key drawn as a key. `_reactions` is the row inside the plate; its first child is the name.
func _build_reactions_row() -> void:
	_reactions_plate = PanelContainer.new()
	_reactions_plate.add_theme_stylebox_override("panel", UiKit.box(Color(0.05, 0.045, 0.04, 0.82), 10, UiKit.COL_PANEL_EDGE, 16.0, 7.0))
	_reactions_plate.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_reactions_plate.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_reactions_plate.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_reactions_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reactions_plate.visible = false
	add_child(_reactions_plate)
	_reactions = HBoxContainer.new()
	_reactions.add_theme_constant_override("separation", 8)
	_reactions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reactions.visible = false
	_reactions_plate.add_child(_reactions)
	_reactions.add_child(_make_label(REACTIONS_FONT))
	for key: int in REACTION_KEYS:
		var gap: Control = Control.new()
		gap.custom_minimum_size = Vector2(10.0, 0.0)
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_reactions.add_child(gap)
		var cap: PanelContainer = PanelContainer.new()
		cap.add_theme_stylebox_override("panel", UiKit.box(UiKit.COL_BUTTON_HOVER, 5, UiKit.COL_TEXT_DIM, 8.0, 1.0))
		cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var letter: Label = _make_label(REACTIONS_FONT - 2)
		letter.text = OS.get_keycode_string(key as Key)
		letter.add_theme_color_override("font_color", UiKit.COL_ACCENT)
		cap.add_child(letter)
		_reactions.add_child(cap)
		var words: Label = _make_label(REACTIONS_FONT)
		words.text = String(TableTalk.REACTIONS[REACTION_KEYS[key]]["label"])
		words.add_theme_color_override("font_color", UiKit.COL_TEXT)
		_reactions.add_child(words)


## A centred row at the bottom: a name label (in the speaker's colour) and a text label. Hidden at first.
func _make_talk_row(font_size: int, text: String) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.visible = false
	row.add_child(_make_label(font_size))
	var words: Label = _make_label(font_size)
	words.text = text
	if not text.is_empty():
		words.add_theme_color_override("font_color", UiKit.COL_TEXT_DIM)
	row.add_child(words)
	return row


# --------------------------------------------------------------------------------------------
# Local input and the frame loop
# --------------------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if _player == null or (not _autotest_dir.is_empty() and not _probe_input):
		return
	if _probe_input and event is InputEventMouse:
		_probe_events += 1
	if _station != null and not _menu.visible:
		# At the arcade or the PC every key and the mouse are the machine's; Esc leaves it.
		if event is InputEventKey:
			var key_event: InputEventKey = event
			var fresh: bool = key_event.pressed and not key_event.echo
			if fresh and key_event.physical_keycode == KEY_ESCAPE:
				_leave_station()
			elif not _station_key(key_event) and fresh and key_event.physical_keycode == KEY_TAB:
				_phone_up()
		elif event is InputEventMouse:
			_station_mouse(event)
		return
	if _fight != null and (_fight.is_player_dead() or _fight.is_escaping()):
		if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo \
				and (event as InputEventKey).physical_keycode == KEY_ESCAPE:
			if _fight_hud == null or not _fight_hud.is_end_shown():
				_set_menu_open(not _menu.visible)
		return
	var player_grabbed: bool = _fight != null and _fight.is_player_grabbed()
	if player_grabbed and not _menu.visible:
		if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
			var gkey: Key = (event as InputEventKey).physical_keycode
			if gkey == KEY_ESCAPE:
				if _settings.visible:
					_show_settings(false)
				else:
					_set_menu_open(not _menu.visible)
			elif gkey == KEY_E or gkey == KEY_SPACE:
				_fight.struggle()
			return
		if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var gturn: Vector2 = (event as InputEventMouseMotion).screen_relative * LOOK_SPEED * GameSettings.mouse_sensitivity() * 0.15
			_player.add_look(-gturn.x, -gturn.y)
			return
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				return
			if (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
				_fight.struggle()
		return
	if event is InputEventKey and not _menu.visible and _phone.is_up() and _phone.type_key(event as InputEventKey):
		return          # a message being written
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var key: Key = (event as InputEventKey).physical_keycode
		if _phone.is_up():
			if key == KEY_TAB or key == KEY_ESCAPE:
				_phone_down()
			else:
				_phone.key(key)
			return
		if key == KEY_ESCAPE:
			if _settings.visible:
				_show_settings(false)
			elif _card_table.rules_shown():
				_card_table.close_rules()
			elif _player.is_focused() and _station == null:
				_get_up()
			else:
				_set_menu_open(not _menu.visible)
		elif _menu.visible:
			return
		elif key == KEY_F:
			if _player.is_focused():
				_leave_focus()
			elif _fight != null and _fight.running and not _options(_player).has(VERB_FOCUS):
				_fight.melee_shove()
			else:
				_act(_player, VERB_FOCUS)
		elif key == KEY_Q and _fight != null and _fight.running and not _player.is_focused():
			_fight.melee_shove()
		elif key == KEY_TAB:
			_phone_up()
		elif key == KEY_L and _night != null and _night.is_dark():
			set_torch(not torch_on())
		elif _player.is_focused() and REACTION_KEYS.has(int(key)):
			_react(REACTION_KEYS[int(key)])
		elif _player.is_focused():
			if key == KEY_E and not _card_table.rules_shown():
				_get_up()
			return
		elif key == KEY_E:
			_act(_player, VERB_INTERACT)
		elif key == KEY_SPACE:
			_player.jump()
		elif key == KEY_V:
			_player.set_first_person(not _player.is_first_person())
		elif key == KEY_R and _gun != null:
			_gun.reload()
		return
	if _menu.visible:
		return
	if _phone.is_up():
		if _phone.is_aiming():
			_aim_phone(event, Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)
		elif event is InputEventMouse:
			_phone.mouse(event as InputEventMouse, _container.get_local_mouse_position())
		return
	if _player.is_focused():
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
			var button: MouseButton = (event as InputEventMouseButton).button_index
			if (button == MOUSE_BUTTON_WHEEL_UP or button == MOUSE_BUTTON_WHEEL_DOWN) and not _card_table.rules_shown():
				_zoom_at(_container.get_local_mouse_position(), 1 if button == MOUSE_BUTTON_WHEEL_UP else -1)
			else:
				_focus_click(button)
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion: InputEventMouseMotion = event
		# screen_relative is in real pixels; relative would change with the size of the window.
		if _crate != null and _crate.lifting:
			# The hand is on the crate's lid: the mouse lifts it and the view stays.
			_crate.lift_by(-motion.screen_relative.y)
			return
		var turn: Vector2 = motion.screen_relative * LOOK_SPEED * GameSettings.mouse_sensitivity()
		if _gun != null:
			turn *= _gun.look_scale()
		_player.add_look(-turn.x, -turn.y)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		var button: MouseButton = (event as InputEventMouseButton).button_index
		if button == MOUSE_BUTTON_LEFT:
			if _options(_player).get(VERB_PRIMARY, {}).has("hold"):
				# A thing that can be thrown: what the button does is known when it is let go.
				_throw_press = 0.0
			else:
				primary_click()
		elif button == MOUSE_BUTTON_RIGHT:
			if _throw_press >= THROW_HOLD_SEC:
				_throw_press = -1.0         # the throw is called off, the thing stays in the hand
			else:
				_throw_press = -1.0
				_act(_player, VERB_SECONDARY)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and _throw_press >= 0.0:
		left_released()


## The left button is let go with a throwable thing in the hand: a click puts it down, a hold throws it.
func left_released() -> void:
	var held_for: float = _throw_press
	_throw_press = -1.0
	var option: Dictionary = _options(_player).get(VERB_PRIMARY, {})
	if held_for >= THROW_HOLD_SEC:
		if option.has("hold"):
			(option["hold"] as Callable).call()
	elif held_for >= 0.0 and option.has("run"):
		(option["run"] as Callable).call()


## How far the throw is wound up (0..1), for the hand and the prompt.
func throw_wind_up() -> float:
	return smoothstep(THROW_HOLD_SEC * 0.4, THROW_HOLD_SEC, _throw_press) if _throw_press > 0.0 else 0.0


func _process(delta: float) -> void:
	if _state == null:
		return
	_state.tick(delta)
	if _arcade != null:
		_arcade.tick(delta)
	if _pc != null:
		_pc.tick(delta)
	if _throw_press >= 0.0:
		_throw_press = _throw_press + delta if not _state.held_prop(_me).is_empty() and _station == null and not _menu.visible else -1.0
	_tick_drinks(delta)
	_tick_served(delta)
	_tick_table_sips(delta)
	_tick_lost_box(delta)
	# The neon hums while it gives light, with its flicker (the room's level follows its plug and its rocker).
	var neon_level: float = _room.get_light_level("neon")
	if neon_level > NEON_HUM_MIN_LEVEL:
		if not _neon_hum.playing:
			_neon_hum.play()
		_neon_hum.volume_db = NEON_HUM_DB + NEON_HUM_NEAR_DB + linear_to_db(neon_level)
	elif _neon_hum.playing:
		_neon_hum.stop()
	# The stove: the firebox shows the fire as it is, and the room gets the light that fits its stage.
	if _room.stove != null:
		_room.stove.show_fire(_state.stove)
	var firelight: Dictionary = StoveView.room_light(_state.stove)
	_room.set_fire_tone(firelight["tint"], float(firelight["flicker"]), float(firelight["pace"]))
	if absf(float(firelight["level"]) - _room.get_fire_level()) > 0.002:
		_room.set_fire_level(float(firelight["level"]))
	var curtain_target: float = 1.0 if _state.curtains_closed else 0.0
	if not is_equal_approx(_curtain_amount, curtain_target):
		_curtain_amount = move_toward(_curtain_amount, curtain_target, delta / CURTAIN_SEC)
		_room.set_curtains_closed(smoothstep(0.0, 1.0, _curtain_amount))
	var front_target: float = 1.0 if _state.front_curtains_closed else 0.0
	if not is_equal_approx(_front_curtain_amount, front_target):
		_front_curtain_amount = move_toward(_front_curtain_amount, front_target, delta / CURTAIN_SEC)
		_room.set_front_curtains_closed(smoothstep(0.0, 1.0, _front_curtain_amount))

	if _autotest_dir.is_empty():
		var direction: Vector2 = Vector2.ZERO
		if _can_walk():
			direction.x = float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)) \
					- float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT))
			direction.y = float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)) \
					- float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN))
		_player.set_move(direction, Input.is_physical_key_pressed(KEY_SHIFT))
		if _hint.visible:
			_hint_left -= delta
			_hint.modulate.a = clampf(_hint_left, 0.0, 1.0)
			_hint.visible = _hint_left > 0.0
	if _card_table != null and _card_table.is_prepared():
		_card_table.tick(delta)
		if _player.is_focused() and _station == null and _autotest_dir.is_empty() and not _menu.visible and not _phone.is_up():
			_update_zoom(delta)
			if _card_table.dragging():
				# The lid follows the pointer while the left button is held.
				if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
					var camera: Camera3D = _player.active_camera()
					var point: Vector2 = _container.get_local_mouse_position()
					_card_table.drag_to(camera.project_ray_origin(point), camera.project_ray_normal(point))
				else:
					_card_table.drag_end()
			else:
				_update_table_hover()
			if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and bool(_card_table.hovered().get("repeat", false)):
				_repeat_left -= delta
				if _repeat_left <= 0.0:
					_repeat_left = DEAL_REPEAT_SEC
					_card_table.click()
	if _station != null and _station == _record_player:
		# At the gramophone the view steps back while a record is handled: the camera follows it once its own
		# blend to the station has ended.
		_record_player.camera_free = not _player.focus_blending()
		_player.nudge_focus(_record_player.focus_view(), _record_player.focus_fov())
	_tick_climate(delta)
	if _talk != null:
		_talk.set_warmth(_room_warmth())
		_talk.tick(delta)
	_tick_evening(delta)
	_tick_night(delta)
	_tick_outside(delta)
	_tick_crate_and_gun(delta)
	_update_talk_hud()
	_notice_left = maxf(_notice_left - delta, 0.0)
	if _fight != null and (_fight.is_player_grabbed() or _fight.is_player_dead()):
		_prompt.text = ""
	elif _phone.is_aiming():
		_prompt.text = AIM_PROMPT
	elif _phone.is_up():
		_prompt.text = "[Tab] Schovat mobil    [Backspace] Zpět"
	elif _station != null:
		_prompt.text = _station_prompt()
	elif _fight != null and _fight.is_escaping():
		_prompt.text = ""
	else:
		_prompt.text = _focus_prompt() if _player.is_focused() else _prompt_text(_options(_player))
		if _throw_press >= THROW_HOLD_SEC and not _player.is_focused():
			_prompt.text = THROW_READY_PROMPT
	if _notice_left > 0.0 and not _phone.is_up() and not (_fight != null and (_fight.is_player_grabbed() or _fight.is_player_dead())):
		# A notice stands above the keys and does not hide them.
		_prompt.text = _notice if _prompt.text.is_empty() else "%s\n%s" % [_notice, _prompt.text]


## The keys move the player: not in the menu, not at the arcade or the PC, not while grabbed/dead/escaping/working under hood, and with the phone up only in the camera mode.
func _can_walk() -> bool:
	return not _menu.visible and _station == null and (not _phone.is_up() or _phone.is_aiming()) \
			and not (_fight != null and (_fight.is_player_grabbed() or _fight.is_player_dead() or _fight.is_escaping() or _fight.is_hood_working()))


## The camera mode (Foťák open with the phone up): the mouse turns the view, the left button takes a
## photo, the wheel zooms, the right button goes back to the phone. `captured`: the mouse is the
## game's (else the first click only takes it back).
func _aim_phone(event: InputEvent, captured: bool) -> void:
	if event is InputEventMouseMotion and captured:
		var turn: Vector2 = (event as InputEventMouseMotion).screen_relative * LOOK_SPEED * GameSettings.mouse_sensitivity()
		_player.add_look(-turn.x, -turn.y)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		match (event as InputEventMouseButton).button_index:
			MOUSE_BUTTON_LEFT:
				if captured:
					_phone.shoot()
				else:
					Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			MOUSE_BUTTON_RIGHT:
				_phone.key(KEY_BACKSPACE)
			MOUSE_BUTTON_WHEEL_UP:
				_phone.zoom(1)
			MOUSE_BUTTON_WHEEL_DOWN:
				_phone.zoom(-1)


func _set_menu_open(open: bool) -> void:
	_menu.visible = open
	if _grab_toggle_button != null:
		_grab_toggle_button.visible = _fight != null and _fight.running and _net == null
		_update_grab_toggle_label()
	_crosshair.visible = not open and not _player.is_focused()
	_prompt.visible = not open
	_show_settings(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open or (_player.is_focused() and _station == null) else Input.MOUSE_MODE_CAPTURED
	if open:
		_resume_button.grab_focus()


func _update_grab_toggle_label() -> void:
	if _grab_toggle_button != null and _fight != null:
		_grab_toggle_button.text = "Chycení mrtvými: %s" % ("Zapnuto" if _fight.grab_enabled else "Vypnuto")


func _show_settings(open: bool) -> void:
	_settings.visible = open
	_menu_panel.visible = not open
	if open:
		_settings.focus_back()
	elif _menu.visible:
		_resume_button.grab_focus()


# --------------------------------------------------------------------------------------------
# Focus on the table: the card game
# --------------------------------------------------------------------------------------------

## Direction from the middle of the table to a seat, level with the floor.
func _seat_dir(seat_id: String) -> Vector3:
	var offset: Vector3 = _room.seat_transform(seat_id).origin - _room.table_center()
	return Vector3(offset.x, 0.0, offset.z).normalized()


func _enter_focus() -> void:
	var seat_id: String = _state.seat_of(_player.participant_id)
	if seat_id.is_empty() or _player.is_focused():
		return
	_focus_dir = _seat_dir(seat_id)
	_zoom = 0.0
	_zoom_goal = 0.0
	_zoom_aim = Vector3.ZERO
	_zoom_aim_goal = Vector3.ZERO
	var rest: Transform3D = CardTable.focus_view(_room.table_center(), _focus_dir)
	_player.enter_focus(rest, CardTable.FOCUS_FOV)
	_card_table.set_view(rest)
	_crosshair.visible = false
	_prompt.offset_bottom = PROMPT_BOTTOM_FOCUS
	if _autotest_dir.is_empty():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_card_table.focus_started(_focus_dir)


func _leave_focus() -> void:
	_player.leave_focus()
	_card_table.clear_hover()
	_card_table.focus_ended()
	_crosshair.visible = true
	_prompt.offset_bottom = PROMPT_BOTTOM
	if _autotest_dir.is_empty():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## The table under the mouse pointer.
func _update_table_hover() -> void:
	var camera: Camera3D = _player.active_camera()
	var point: Vector2 = _container.get_local_mouse_position()
	_card_table.hover_ray(camera.project_ray_origin(point), camera.project_ray_normal(point))


## The mouse wheel in focus mode: `steps` notches in (positive) or out, with the pointer at `pixel`.
## Zooming in keeps what is under the pointer under the pointer; zooming out leads back to the view at rest.
func _zoom_at(pixel: Vector2, steps: int) -> void:
	var amount: float = clampf(_zoom_goal + ZOOM_STEP * float(steps), 0.0, 1.0)
	if _player.focus_blending() or is_equal_approx(amount, _zoom_goal):
		return
	if steps > 0:
		var camera: Camera3D = _player.active_camera()
		var view_size: Vector2 = camera.get_viewport().get_visible_rect().size
		var screen: Vector2 = Vector2(pixel.x / view_size.x * 2.0 - 1.0, 1.0 - pixel.y / view_size.y * 2.0)
		var center: Vector3 = _room.table_center()
		var point: Vector3 = CardTable.zoom_point(center, camera.project_ray_origin(pixel), camera.project_ray_normal(pixel))
		_zoom_aim_goal = CardTable.zoom_aim(center, _focus_dir, amount, point, screen, view_size.x / view_size.y)
	else:
		# Back towards the view at rest; the lean over the table fades with the zoom by itself.
		_zoom_aim_goal = Vector3(_zoom_aim_goal.x * amount / _zoom_goal, _zoom_aim_goal.y * amount / _zoom_goal, _zoom_aim_goal.z)
	_zoom_goal = amount


## Moves the view towards the zoom the wheel has set. With `delta` below zero it arrives at once.
func _update_zoom(delta: float) -> void:
	if _zoom == _zoom_goal and _zoom_aim == _zoom_aim_goal:
		return
	var weight: float = 1.0 if delta < 0.0 else 1.0 - exp(-ZOOM_SPEED * delta)
	_zoom = lerpf(_zoom, _zoom_goal, weight)
	_zoom_aim = _zoom_aim.lerp(_zoom_aim_goal, weight)
	if absf(_zoom - _zoom_goal) < 0.002 and _zoom_aim.distance_to(_zoom_aim_goal) < 0.0005:
		_zoom = _zoom_goal
		_zoom_aim = _zoom_aim_goal
	var view: Transform3D = CardTable.zoom_view(_room.table_center(), _focus_dir, _zoom, _zoom_aim)
	var fov: float = CardTable.zoom_fov(_zoom)
	_player.nudge_focus(view, fov)
	_card_table.set_view(view, fov)


func _focus_click(button: MouseButton) -> void:
	if _card_table.rules_shown():
		_card_table.close_rules()
	elif button == MOUSE_BUTTON_LEFT:
		_update_table_hover()
		if bool(_card_table.hovered().get("drag", false)):
			# The lid is pulled, not clicked: the drag goes on in `_process`.
			var camera: Camera3D = _player.active_camera()
			var point: Vector2 = _container.get_local_mouse_position()
			_card_table.drag_start(camera.project_ray_origin(point), camera.project_ray_normal(point))
			return
		if _card_table.hovered().is_empty():
			var table_mug: String = _table_mug_under_pointer()
			if not table_mug.is_empty():
				_state.request_table_sip(_me, table_mug)
				return
		_card_table.click()
		_repeat_left = DEAL_REPEAT_SEC * 3.0
	elif button == MOUSE_BUTTON_RIGHT:
		_update_table_hover()
		_card_table.secondary()


func _focus_prompt() -> String:
	var parts: PackedStringArray = PackedStringArray([_card_table.status_text()])
	if _card_table.rules_shown():
		parts.append("[LTM] Zavřít pravidla")
		return "    ".join(parts)
	var hovered: Dictionary = _card_table.hovered()
	if not hovered.is_empty():
		parts.append("[LTM] %s" % hovered["text"])
		if hovered.has("alt_text"):
			parts.append("[PTM] %s" % hovered["alt_text"])
	elif not _table_mug_under_pointer().is_empty():
		parts.append("[LTM] Napít se")
	if _card_table.can_skip():
		parts.append("[PTM] Nepoužít sílu")
	parts.append("[Kolečko] Přiblížit")
	parts.append("[F] Rozhlédnout se")
	parts.append("[E] Vstát")
	return "    ".join(parts)


## The game from the box is laid out for everybody who sits at the table.
func _on_table_game_opened(_prop_id: String, participant: int) -> void:
	var seated: Dictionary[String, int] = _state.seated()
	var seats: Array[Dictionary] = []
	var start_angle: float = 0.0
	for seat_id: String in seated:
		var who: int = seated[seat_id]
		var body: PlayerController = _participants.get(who)
		if body == null:
			continue
		var dir: Vector3 = _seat_dir(seat_id)
		var seat_name: String = body.appearance.display_name if body.appearance != null else ""
		var card_seat: Dictionary = {"participant": who, "name": seat_name if not seat_name.is_empty() else "Hráč", "dir": dir,
				"eye": _room.seat_transform(seat_id).origin + Vector3.UP * 0.74, "rig": body.rig,
				"npc": who != _me and _net == null, "angle": atan2(dir.x, dir.z)}
		if bool(card_seat["npc"]) and _friend_sheets != null:
			# A friend plays cards their own way wherever they sit (their sheet).
			card_seat["profile"] = _friend_sheets.play_profile(_sheet_index(who))
		seats.append(card_seat)
		if who == participant:
			start_angle = atan2(dir.x, dir.z)
	if seats.size() < CardGameRules.MIN_SEATS:
		if not mirror:
			_state.request_pack_table_game(participant)
		return
	# Playing order: clockwise seen from above, starting with whoever opened the box.
	seats.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return fposmod(start_angle - float(a["angle"]), TAU) < fposmod(start_angle - float(b["angle"]), TAU))
	seats = seats.slice(0, CardGameRules.MAX_SEATS)
	var local: int = -1
	for index: int in range(seats.size()):
		if int(seats[index]["participant"]) == _me:
			local = index
	var testing: bool = not _autotest_dir.is_empty()
	if mirror:
		_card_rules = CardRulesMirror.new(seats.size(), local)
	else:
		_card_rules = CardGameRules.new(seats.size(), 2026 if testing else randi(), {"end_score": TEST_END_SCORE} if testing else {})
	if _net != null and not mirror:
		# Before the table listens: what the others are told is the state right after each event.
		var players: PackedInt32Array = PackedInt32Array()
		for seat: Dictionary in seats:
			players.append(int(seat["participant"]))
		_cards_host = CardRulesHost.new(_card_rules, players, _me)
		_cards_host.out.connect(func(seat: int, what: StringName, args: Array) -> void:
			_net.tell_player(players[seat], &"cards", what, args))
	_card_rules.happened.connect(_on_match_event)
	_card_table.open(_card_rules, seats, local)
	if _net != null:
		if mirror:
			_net.add_part(&"cards", _card_rules)
		else:
			_net.add_part(&"cards", _cards_host)
	_start_table_talk(seats, testing)


func _on_table_game_packed(_prop_id: String, _participant: int) -> void:
	_stop_table_talk()
	_card_table.close()
	if _net != null:
		_net.remove_part(&"cards")
	_cards_host = null
	_card_rules = null
	_point_friends_at_player()


## The friends at the table talk while the game is out (`TableTalk`): their moods follow the cards and
## the stove, their lines show as subtitles, their faces follow their moods.
func _start_table_talk(seats: Array[Dictionary], testing: bool) -> void:
	_stop_table_talk()
	_talk = TableTalk.new()
	var talk_seats: Array[Dictionary] = []
	_talk_names = PackedStringArray()
	_talk_participants = PackedInt32Array()
	_talk_colors.clear()
	for index: int in range(seats.size()):
		var npc: bool = bool(seats[index]["npc"])
		# A friend's temperament and own lines are theirs, not the chair's (their sheet).
		var sheet_index: int = _sheet_index(int(seats[index]["participant"])) if npc and _friend_sheets != null else -1
		talk_seats.append({"npc": npc, "character": _friend_sheets.temperament(sheet_index) if sheet_index >= 0 else TableTalk.character_for(index),
				"lines": _friend_sheets.sheet(sheet_index).get("lines", {}) if sheet_index >= 0 else {}})
		_talk_participants.append(int(seats[index]["participant"]))
		_talk_names.append(String(seats[index]["name"]))
		var friend_index: int = int(seats[index]["participant"]) - LOCAL_PARTICIPANT - 1
		_talk_colors.append(FRIEND_COLORS[posmod(friend_index, FRIEND_COLORS.size())] if npc else UiKit.COL_TEXT)
	var problems: PackedStringArray = _talk.setup(TableTalk.read_file(), talk_seats, 2026 if testing else randi())
	for problem: String in problems:
		push_error("TableTalk: %s: %s" % [TableTalk.DEFAULT_FILE, problem])
	_talk.set_warmth(_room_warmth())
	_card_rules.happened.connect(_talk.on_event)
	_talk.spoke.connect(_on_friend_spoke)
	# The cold is one of the room's events: whoever feels it first, one friend says so.
	_talk.comfort_changed.connect(func(_seat: int, cold: bool) -> void: room_event("too_cold" if cold else "warm_again"))
	_card_table.resting_face = _talk.resting_face
	_talk_hud_seats = Vector2i(-1, -1)


func _stop_table_talk() -> void:
	if _talk == null:
		return
	if _card_rules != null and _card_rules.happened.is_connected(_talk.on_event):
		_card_rules.happened.disconnect(_talk.on_event)
	_talk.spoke.disconnect(_on_friend_spoke)
	_card_table.resting_face = Callable()
	_talk = null
	_talk_participants = PackedInt32Array()
	_update_talk_hud()


## A friend's answer to a reaction comes with a face.
func _on_friend_spoke(seat: int, _text: String, face: int) -> void:
	if face >= 0:
		_card_table.show_face(seat, face as CharacterRig.ExpressionState, FACE_ANSWER_SEC)


## The player's quick reaction to the friend on turn (keys 1 to 4 while the eyes are on the table).
func _react(kind: StringName) -> bool:
	return _talk != null and _talk.react(kind)


## The subtitle of the line being said, and the reaction keys while a reaction is possible; above the prompt.
func _update_talk_hud() -> void:
	var line: Dictionary = _talk.current() if _talk != null else {}
	var hud_free: bool = not _menu.visible and not _phone.is_up()
	var speaker: int = int(line.get("seat", -1)) if hud_free else -1
	# The keys stay in sight for the friend's whole turn and a while after; dim while a reaction cannot be given yet.
	var target: int = _talk.reaction_target() if hud_free and _talk != null and _player.is_focused() and _station == null else -1
	var who: String = ""
	var color: Color = Color.WHITE
	var words: String = ""
	if speaker >= 0:
		who = _talk_names[speaker]
		color = _talk_colors[speaker]
		words = String(line["text"])
	elif hud_free and not _evening_line.is_empty():
		who = String(_evening_line["name"])
		color = _evening_line["color"]
		words = String(_evening_line["text"])
	_subtitle.visible = not words.is_empty()
	(_subtitle.get_child(0) as Label).visible = not who.is_empty()      # what everybody is told has no speaker
	_reactions.visible = target >= 0
	_reactions_plate.visible = target >= 0
	_reactions_plate.modulate.a = 1.0 if target < 0 or _talk.can_react() else REACTIONS_WAIT_ALPHA
	if _subtitle.visible:
		(_subtitle.get_child(1) as Label).text = words
		if who != _subtitle_who:
			(_subtitle.get_child(0) as Label).text = "%s:" % who
			(_subtitle.get_child(0) as Label).add_theme_color_override("font_color", color)
	_subtitle_who = who
	if target >= 0 and target != _talk_hud_seats.y:
		(_reactions.get_child(0) as Label).text = _talk_names[target]
		(_reactions.get_child(0) as Label).add_theme_color_override("font_color", _talk_colors[target])
	_talk_hud_seats = Vector2i(speaker, target)
	var more_lines: float = _prompt.text.count("\n") * PROMPT_LINE
	_reactions_plate.offset_bottom = _prompt.offset_bottom - REACTIONS_ABOVE_PROMPT - more_lines
	_subtitle.offset_bottom = _reactions_plate.offset_bottom - REACTIONS_PLATE_HEIGHT if target >= 0 else _prompt.offset_bottom - SUBTITLE_ABOVE_PROMPT - more_lines
	_reactions_plate.offset_top = _reactions_plate.offset_bottom
	_subtitle.offset_top = _subtitle.offset_bottom


func _on_quality_changed(preset: int) -> void:
	_quality = preset as QualitySettings.Preset
	QualitySettings.apply(_quality, _world, _room.environment)


# --------------------------------------------------------------------------------------------
# What a participant can do right now
# --------------------------------------------------------------------------------------------

## The actions open to a participant: verb -> {text, run}. `info` has a text only.
func _options(player: PlayerController) -> Dictionary[StringName, Dictionary]:
	var out: Dictionary[StringName, Dictionary] = _aimed_options(player)
	if player == _player and _fight != null and _fight.evening_mode and not out.has(VERB_INTERACT):
		var car: Dictionary = _fight.car_offer(player.global_position)
		if car.has("run"):
			out[VERB_INTERACT] = car
		elif car.has("info"):
			out[VERB_INFO] = {"text": car["info"]}
	return out


## What the thing under the crosshair, the thing in the hand or the seat offers.
func _aimed_options(player: PlayerController) -> Dictionary[StringName, Dictionary]:
	var out: Dictionary[StringName, Dictionary] = {}
	var who: int = player.participant_id
	if not _state.seat_of(who).is_empty():
		out[VERB_INTERACT] = {"text": "Vstát", "run": func() -> void: _state.request_stand(who)}
		if player == _player and _card_table != null and _card_table.is_prepared():
			if _cards_on_table():
				out[VERB_FOCUS] = {"text": "Ke kartám", "run": _enter_focus}
			else:
				out[VERB_INFO] = {"text": "Na stole chybí krabička s kartami"}
		if player == _player:
			var table_mug: String = _table_mug_under_pointer()
			if not table_mug.is_empty():
				out[VERB_PRIMARY] = {"text": "Napít se", "run": func() -> void: _state.request_table_sip(who, table_mug)}
		return out
	var target: Node = player.aim_target()
	var zone: InteractZone = target as InteractZone
	var held: String = _state.held_prop(who)
	if not held.is_empty():
		# A click puts the thing down; only the button held and let go throws it (play test with Eda, F6a and F7a: a
		# thrown card box and thrown wood were accidents). The right button still puts down, without a word in the prompt.
		var put_down: Callable = func() -> void: _state.request_release(who, ClubhouseState.RELEASE_PUT)
		out[VERB_PRIMARY] = {"text": "Položit", "run": put_down, "hold_text": "Hodit",
				"hold": func() -> void: _state.request_release(who, ClubhouseState.RELEASE_THROW)}
		out[VERB_SECONDARY] = {"text": "Položit", "run": put_down, "quiet": true}
		if player == _player and zone != null and zone.kind == InteractZone.KIND_KEY and not _has_crate_key:
			out[VERB_INTERACT] = {"text": "Vzít klíč", "run": take_crate_key}
		if player == _player and zone != null and zone.kind == InteractZone.KIND_CRATE and _crate != null and _night != null:
			if _crate_blocked_by_boards():
				out[VERB_INFO] = {"text": NightCrate.INFO_BLOCKED}
			elif _night.stage == NightTurn.Stage.CRATE and _crate.lock_off:
				# The lid goes up with the mouse while the button is held (`_tick_crate_and_gun`, the mouse's motion).
				out[VERB_PRIMARY] = {"text": NightCrate.TEXT_LIFT, "run": func() -> void: _crate.begin_lift()}
			elif _night.stage == NightTurn.Stage.CRATE and _has_crate_key:
				out[VERB_INTERACT] = {"text": NightCrate.TEXT_UNLOCK, "run": unlock_crate}
			elif _night.stage == NightTurn.Stage.CRATE:
				out[VERB_INFO] = {"text": NightCrate.INFO_KEY}
			elif _crate.gun_there:
				out[VERB_INTERACT] = {"text": NightCrate.TEXT_TAKE, "run": take_gun}
		if zone != null and zone.kind == InteractZone.KIND_DOOR:
			_door_option(out)
		if zone != null and zone.kind == InteractZone.KIND_GATE:
			_gate_option(out)
		if _is_vessel(held):
			_vessel_options(player, held, out)
		if _state.prop_kind(held) == ClubhouseState.KIND_MUG:
			_drink_option(who, held, out)
		if player == _player and zone != null and zone.kind == InteractZone.KIND_TEA:
			_tea_options(zone, held, out)
		if zone != null and zone.kind == InteractZone.KIND_STOVE and _state.prop_kind(held) == ClubhouseState.KIND_KETTLE:
			_kettle_to_stove_option(who, out)
		if zone != null and zone.kind == InteractZone.KIND_STOVE and _state.prop_kind(held) == ClubhouseState.KIND_LOG:
			if _state.can_add_log(who):
				if player == _player and _stove_station != null:
					out[VERB_INTERACT] = {"text": "Přiložit", "run": func() -> void: _enter_station(_stove_station)}
				else:
					out[VERB_INTERACT] = {"text": "Přiložit", "run": func() -> void: _state.request_add_log(who)}
			else:
				out[VERB_INFO] = {"text": "Kamna jsou plná"}
		return out
	if target is PropBody:
		var prop: PropBody = target
		if _state.can_pick_up(who, prop.prop_id) and not (player == _player and _gun != null and _gun.has_gun):
			out[VERB_PRIMARY] = {"text": "Vzít %s" % prop.label(), "run": func() -> void: _state.request_pick_up(who, prop.prop_id)}
	elif zone != null and player == _player and _busy_zone(zone):
		out[VERB_INFO] = {"text": STATION_BUSY}
	elif zone != null:
		match zone.kind:
			InteractZone.KIND_STOVE:
				if _state.stove_lit:
					if _state.stove.door_open:
						out[VERB_INTERACT] = {"text": "Zavřít dvířka", "run": func() -> void: _state.request_stove_door(who, false)}
					else:
						out[VERB_INFO] = {"text": "Kamna hoří"}
				elif _state.can_light_stove():
					if player == _player and _stove_station != null:
						out[VERB_INTERACT] = {"text": "Zatopit", "run": func() -> void: _enter_station(_stove_station)}
					else:
						out[VERB_INTERACT] = {"text": "Zatopit", "run": func() -> void: _state.request_light_stove(who)}
				elif _state.can_prepare_stove():
					out[VERB_INTERACT] = {"text": "Připravit oheň", "run": func() -> void: _state.request_prepare_stove(who)}
				else:
					out[VERB_INFO] = {"text": "V kamnech je jen žhavo"}
				if _state.tea.kettle_spot == TeaState.SPOT_STOVE and _tea_view != null and _state.can_pick_up(who, _tea_view.kettle_id()) \
						and not (player == _player and _gun != null and _gun.has_gun):
					out[VERB_PRIMARY] = {"text": "Vzít konev", "run": func() -> void: _state.request_pick_up(who, _tea_view.kettle_id())}
			InteractZone.KIND_TEA:
				if player == _player:
					_tea_options(zone, "", out)
			InteractZone.KIND_CURTAINS:
				if zone.id == FRONT_CURTAINS_ID:
					out[VERB_INTERACT] = {"text": "Roztáhnout závěsy" if _state.front_curtains_closed else "Zatáhnout závěsy",
							"run": func() -> void: _state.request_toggle_front_curtains(who)}
				else:
					out[VERB_INTERACT] = {"text": "Roztáhnout závěsy" if _state.curtains_closed else "Zatáhnout závěsy",
							"run": func() -> void: _state.request_toggle_curtains(who)}
			InteractZone.KIND_SEAT:
				if _state.can_sit(who, zone.id):
					out[VERB_INTERACT] = {"text": "Sednout si", "run": func() -> void: _state.request_sit(who, zone.id)}
			InteractZone.KIND_ARCADE:
				if player == _player and _arcade != null:
					if _arcade.is_powered():
						out[VERB_INTERACT] = {"text": ARCADE_PLAY, "run": func() -> void: _enter_station(_arcade)}
					else:
						out[VERB_INFO] = {"text": "Automat není zapojený"}
			InteractZone.KIND_DOOR:
				if player == _player:
					_door_option(out)
			InteractZone.KIND_GATE:
				if player == _player:
					_gate_option(out)
			InteractZone.KIND_AMMO:
				if player == _player and _fight != null and _fight.evening_mode and not bool(_fight.ammo_taken.get(zone.id, false)):
					var pickup_id: String = zone.id
					out[VERB_INTERACT] = {"text": "Vzít zásobníky", "run": func() -> void: _fight.take_ammo(pickup_id)}
			InteractZone.KIND_BOARDING:
				var boards: NightBoards = _boards.get(zone.id)
				var camera: Camera3D = player.active_camera()
				if player == _player and boards != null and camera != null:
					var board_key: String = zone.id
					var offer: Dictionary = boards.offer(camera.global_position, -camera.global_basis.z)
					if offer.has("text"):
						out[VERB_PRIMARY] = {"text": offer["text"], "run": func() -> void: _board_click(board_key)}
					elif offer.has("info"):
						out[VERB_INFO] = {"text": offer["info"]}
			InteractZone.KIND_KEY:
				if player == _player and not _has_crate_key:
					out[VERB_INTERACT] = {"text": "Vzít klíč", "run": take_crate_key}
			InteractZone.KIND_CRATE:
				if player == _player and _crate_blocked_by_boards():
					out[VERB_INFO] = {"text": NightCrate.INFO_BLOCKED}
				elif player == _player and _crate != null and _night != null and _night.stage == NightTurn.Stage.CRATE and _crate.lock_off:
					out[VERB_PRIMARY] = {"text": NightCrate.TEXT_LIFT, "run": func() -> void: _crate.begin_lift()}
				elif player == _player and _crate != null and _night != null and _night.stage == NightTurn.Stage.CRATE and _has_crate_key:
					out[VERB_INTERACT] = {"text": NightCrate.TEXT_UNLOCK, "run": unlock_crate}
				elif player == _player and _crate != null and _night != null and _night.stage == NightTurn.Stage.CRATE:
					out[VERB_INFO] = {"text": NightCrate.INFO_KEY}
				elif player == _player and _crate != null and _crate.gun_there:
					out[VERB_INTERACT] = {"text": NightCrate.TEXT_TAKE, "run": take_gun}
				elif player == _player and (_crate == null or not _crate.is_open):
					out[VERB_INFO] = {"text": CRATE_NOTE}
			InteractZone.KIND_PC_TOWER:
				if player == _player and _pc != null:
					out[VERB_INTERACT] = {"text": "Vypnout počítač" if _pc.powered else "Zapnout počítač", "run": _pc.toggle_power}
			InteractZone.KIND_PC_MONITOR:
				if player == _player and _pc != null:
					if _pc.powered:
						out[VERB_INTERACT] = {"text": "Pracovat na počítači", "run": func() -> void: _enter_station(_pc)}
					else:
						out[VERB_INFO] = {"text": "Počítač je vypnutý"}
			_:
				if _controls != null:
					out.merge(_controls.options(zone, who, player == _player))
	return out


## Somebody else stands at what this zone belongs to.
func _busy_zone(zone: InteractZone) -> bool:
	match zone.kind:
		InteractZone.KIND_ARCADE:
			return _station_busy(&"arcade")
		InteractZone.KIND_GRAMOPHONE:
			return _station_busy(&"gramophone")
		InteractZone.KIND_PC_MONITOR, InteractZone.KIND_PC_TOWER:
			return _station_busy(&"pc")
		InteractZone.KIND_STOVE:
			return _station_busy(&"stove") and not _state.stove_lit
	return false


func _door_option(out: Dictionary[StringName, Dictionary]) -> void:
	if _night != null:
		if _night.stage == NightTurn.Stage.BANGING:
			out[VERB_INTERACT] = {"text": "Zamknout", "run": lock_door}
			return
		if _night.stage == NightTurn.Stage.CALL:
			out[VERB_INTERACT] = {"text": "Odemknout", "run": unlock_door}
			return
		if _night.door_locked():
			out[VERB_INFO] = {"text": "Zamčeno"}
			return
	if can_use_door():
		out[VERB_INTERACT] = {"text": "Zavřít dveře" if _door_user_open else "Otevřít dveře", "run": toggle_door}
	elif _night != null and _night.stage == NightTurn.Stage.OPEN:
		out[VERB_INFO] = {"text": "Odemčeno"}


func _gate_option(out: Dictionary[StringName, Dictionary]) -> void:
	if _yard != null and _yard.has_arena() and not _yard.is_dark():
		out[VERB_INTERACT] = {"text": "Zavřít branku" if _gate_user_open else "Otevřít branku", "run": toggle_gate}


func _act(player: PlayerController, verb: StringName) -> bool:
	var option: Dictionary = _options(player).get(verb, {})
	if not option.has("run"):
		return false
	(option["run"] as Callable).call()
	return true


static func _prompt_text(options: Dictionary[StringName, Dictionary]) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for verb: StringName in [VERB_INTERACT, VERB_PRIMARY, VERB_SECONDARY, VERB_FOCUS]:
		if options.has(verb) and not options[verb].get("quiet", false):
			parts.append("[%s] %s" % [VERB_KEYS[verb], options[verb]["text"]])
			if options[verb].has("hold_text"):
				parts.append("[Podrž %s] %s" % [VERB_KEYS[verb], options[verb]["hold_text"]])
	if options.has(VERB_INFO):
		parts.append(String(options[VERB_INFO]["text"]))
	return "    ".join(parts)


# --------------------------------------------------------------------------------------------
# Showing what the state decided
# --------------------------------------------------------------------------------------------

func _on_prop_picked(prop_id: String, participant: int) -> void:
	var body: PropBody = _props.get(prop_id)
	var player: PlayerController = _participants.get(participant)
	if body == null or player == null:
		return
	if mirror and player != _player:
		body.add_collision_exception_with(_player)      # it hangs in the air by the host's word; nobody bumps into it
		return
	body.start_carry(player.hands(), player)
	if player == _player:
		NightYard.set_yard_lit(body, _player_outside)
	player.set_aim_exclusions([body.get_rid()])
	player.set_hold_clearance(body.hold_radius)


func _on_prop_released(prop_id: String, participant: int, how: StringName) -> void:
	var body: PropBody = _props.get(prop_id)
	var player: PlayerController = _participants.get(participant)
	if body == null or player == null:
		return
	if mirror and how != ClubhouseState.RELEASE_BURN:
		# It flies or stands where the host puts it.
		if player == _player:
			body.stop_carry(Vector3.ZERO)
			player.set_aim_exclusions([])
			player.set_hold_clearance(0.0)
		else:
			body.remove_collision_exception_with(_player)
		return
	match how:
		ClubhouseState.RELEASE_THROW:
			body.stop_carry(player.view_direction() * THROW_SPEED + player.velocity)
		ClubhouseState.RELEASE_PUT:
			# Stand it on the surface the participant looks at; with no surface in reach it just drops.
			var hit: Dictionary = player.aim_hit(false)
			if body.is_vessel():
				_stand_vessel(body, player, hit)
			elif not hit.is_empty() and (hit["normal"] as Vector3).y > 0.7:
				var towards_player: Vector3 = -player.view_direction()
				body.put_on(hit["position"], atan2(towards_player.x, towards_player.z))
			else:
				body.stop_carry(player.velocity * 0.5)
		ClubhouseState.RELEASE_SET:
			body.set_down(_tea_station.settled(prop_id, _state.set_down_at[prop_id]) if _tea_station != null else _state.set_down_at[prop_id], true)
		ClubhouseState.RELEASE_BURN:
			body.stop_carry(Vector3.ZERO)
			_props.erase(prop_id)
			body.queue_free()
		_:
			body.stop_carry(player.velocity * 0.5)
	player.set_aim_exclusions([])
	player.set_hold_clearance(0.0)
	if is_instance_valid(body) and body.is_inside_tree():
		var outward: Vector3 = _room.door_outside(1.0) - _room.door_outside(0.0)
		var outside: bool = _yard != null and _yard.has_arena() and (body.global_position - _room.door_outside(0.0)).dot(outward) > 0.0
		NightYard.set_yard_lit(body, outside)


## A kettle or a mug goes down upright on what the participant looks at, or on what is under their hands: it never just
## falls. On the room itself it stands fast; on a loose thing it goes with it.
func _stand_vessel(body: PropBody, player: PlayerController, aimed: Dictionary) -> void:
	var under: Dictionary = aimed
	if under.is_empty() or (under["normal"] as Vector3).y <= 0.7:
		under = _surface_below(player.hands().global_position, player, body)
	if under.is_empty():
		body.stop_carry(player.velocity * 0.5)
		return
	var at: Vector3 = under["position"]
	if body.kind == ClubhouseState.KIND_KETTLE and _room.data["anchors"].has("kettle_stove"):
		var plate: Transform3D = ClubhouseRoom.transform_from(_room.data["anchors"]["kettle_stove"])
		if at.distance_to(plate.origin) < KETTLE_NEAR_PLATE:
			_state.tea.kettle_spot = TeaState.SPOT_STOVE
			body.set_down(plate, true)
			return
	for index: int in range(1 + STAND_TRIES):
		# The spot itself, then two rings round it: not into another thing that stands there.
		var ring: Vector3 = Vector3.ZERO if index == 0 else Vector3.FORWARD.rotated(Vector3.UP, index * TAU / 8.0) * STAND_STEP * (1.0 + floorf((index - 1) / 8.0))
		var found: Dictionary = _surface_below((under["position"] as Vector3) + ring + Vector3.UP * 0.12, player, body) if index > 0 else under
		if not found.is_empty() and absf((found["position"] as Vector3).y - (under["position"] as Vector3).y) < 0.03 and _has_room(body, found["position"], player):
			at = found["position"]
			break
	at = _table_vessel_place(body, at, player)
	var towards_player: Vector3 = -player.view_direction()
	body.put_on(at, atan2(towards_player.x, towards_player.z), under["collider"] is StaticBody3D)


## A mug or the kettle put on the card table goes to the nearest free place outside the cards: on the diagonals
## between the seats and, for a mug, a little to each side of them. Elsewhere `at` stays as it is.
func _table_vessel_place(body: PropBody, at: Vector3, player: PlayerController) -> Vector3:
	var center: Vector3 = _room.table_center()
	if absf(at.y - center.y) > TABLE_TOP_NEAR or Vector2(at.x - center.x, at.z - center.z).length() > float(_room.data["table"]["radius"]):
		return at
	var best: Vector3 = at
	var best_distance: float = INF
	var angles: int = 1 if body.kind == ClubhouseState.KIND_KETTLE else TABLE_VESSEL_ANGLES.size()
	for quarter: int in range(4):
		for index: int in range(angles):
			var angle: float = quarter * TAU / 4.0 + deg_to_rad(TABLE_VESSEL_ANGLES[index])
			var spot: Vector3 = center + Vector3(sin(angle), 0.0, cos(angle)) * TABLE_VESSEL_RING
			var distance: float = Vector2(spot.x - at.x, spot.z - at.z).length()
			if distance < best_distance and _has_room(body, spot, player):
				best = spot
				best_distance = distance
	return best


func _surface_below(from: Vector3, player: PlayerController, body: PropBody) -> Dictionary:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 2.2, ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_PROPS,
			[player.get_rid(), body.get_rid()])
	var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(query)
	return hit if not hit.is_empty() and (hit["normal"] as Vector3).y > 0.7 else {}


## Whether nothing else stands where the body would (a little above the surface, so the surface itself does not count).
func _has_room(body: PropBody, at: Vector3, player: PlayerController) -> bool:
	var shape: CylinderShape3D = CylinderShape3D.new()
	shape.radius = STAND_ROOM[body.kind].x
	shape.height = STAND_ROOM[body.kind].y
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * (shape.height * 0.5 + 0.015))
	query.collision_mask = ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_PROPS
	query.exclude = [player.get_rid(), body.get_rid()]
	return player.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


## Host: a kettle or a mug that fell over, lies on the floor or in the sink is back in its place when somebody steps up
## to the worktop. One that stands on a table stays there.
func _tidy_tea() -> void:
	if _tea_station == null or mirror:
		return
	for prop_id: String in _props:
		var body: PropBody = _props[prop_id]
		if body.is_vessel() and _state.holder_of(prop_id) == 0 and _tea_station.is_lost(body):
			body.set_down(_tea_station.home_of(prop_id), true)
			if body.kind == ClubhouseState.KIND_KETTLE:
				_state.tea.kettle_spot = TeaState.SPOT_COUNTER


## Whether the card box lies where no hand reaches it: at rest on the floor under or right beside the table, or
## fallen out of the room altogether.
func _box_is_lost(box: PropBody) -> bool:
	if not _state.prop_exists(CARD_BOX_ID) or _state.holder_of(CARD_BOX_ID) != 0 or _card_table.owns_box():
		return false
	var offset: Vector3 = box.global_position - _room.table_center()
	if offset.y < -BOX_LOST_FELL_OUT:
		return true
	return offset.y < -BOX_LOST_UNDER and Vector2(offset.x, offset.z).length() < BOX_LOST_REACH \
			and box.linear_velocity.length() < 0.15


## Host: a lost card box never ends the evening. A friend who is in the room says it lies under the table, and a
## moment later it stands on the table again (with nobody there to say it, a notice tells the player).
func _tick_lost_box(delta: float) -> void:
	var box: PropBody = _props.get(CARD_BOX_ID)
	if mirror or _card_table == null or box == null or (_night != null and _night.is_running()) or not _box_is_lost(box):
		_box_lost_for = 0.0
		return
	var before: float = _box_lost_for
	_box_lost_for += delta
	if before < BOX_LOST_SAY_SEC and _box_lost_for >= BOX_LOST_SAY_SEC:
		room_event("box_lost")
	if _box_lost_for >= BOX_LOST_RETURN_SEC:
		_box_lost_for = 0.0
		box_returns += 1
		box.put_on(_room.table_center(), box.rotation.y)
		if _friend_order.is_empty():
			_show_notice(BOX_LOST_NOTICE)


func _on_body_broke(body: PropBody, _impact_speed: float) -> void:
	_state.report_broken(body.prop_id)


func _on_body_knocked(body: PropBody, impact_speed: float) -> void:
	_state.report_knocked(body.prop_id, impact_speed)


func _on_body_pulled_away(body: PropBody) -> void:
	if mirror:
		return
	for participant: int in _participants:
		if _state.held_prop(participant) == body.prop_id:
			_state.request_release(participant, RELEASE_DROP)


func _on_prop_broke(prop_id: String) -> void:
	var body: PropBody = _props.get(prop_id)
	if body == null:
		return
	_props.erase(prop_id)
	var is_mug: bool = body.kind == ClubhouseState.KIND_MUG
	var break_pos: Vector3 = body.global_position + Vector3.UP * (0.04 if is_mug else 0.08)
	var break_vel: Vector3 = body.linear_velocity
	if is_mug and _tea_view != null:
		_tea_view.play(&"mug_break", break_pos, MUG_BREAK_DB)
		_tea_view.forget(prop_id)
	else:
		_play_vase_break(break_pos)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash(prop_id)
	for visual: MeshInstance3D in _shard_visuals(body):
		var shard: RigidBody3D = RigidBody3D.new()
		shard.name = "%s_shard_%d" % [prop_id, _shards.size()]
		shard.mass = SHARD_MASS
		shard.collision_layer = ClubhouseRoom.PHYSICS_PROPS
		shard.collision_mask = ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_PROPS | ClubhouseRoom.PHYSICS_PLAYER | ClubhouseRoom.PHYSICS_DOORWAY
		shard.angular_damp = 0.8
		var shape: CollisionShape3D = CollisionShape3D.new()
		shape.shape = visual.mesh.create_convex_shape(true, false)
		shard.add_child(shape)
		shard.add_child(visual)
		_prop_holder.add_child(shard)
		shard.global_transform = body.global_transform
		# Pieces fly apart from the middle of the vase.
		var local_center: Vector3 = visual.mesh.get_aabb().get_center()
		shard.set_meta(&"center", local_center)
		var outward: Vector3 = body.global_basis * Vector3(local_center.x, 0.0, local_center.z)
		outward = outward.normalized() if outward.length() > 0.001 else Vector3.UP
		shard.linear_velocity = break_vel * 0.5 + outward * rng.randf_range(0.6, 1.8) + Vector3.UP * rng.randf_range(0.2, 1.2)
		shard.angular_velocity = Vector3(rng.randf_range(-8.0, 8.0), rng.randf_range(-8.0, 8.0), rng.randf_range(-8.0, 8.0))
		_shards.append(shard)
	if prop_id == "vase":
		_spawn_vase_key(break_pos, break_vel)
		room_event("vase_broke")
	elif is_mug:
		room_event("mug_broke")
	body.queue_free()


## The pieces a breaking thing falls into, each with its look: the vase's are meshes of the room's model, a mug's
## come from their own small model (`MugShards`).
func _shard_visuals(body: PropBody) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if body.kind == ClubhouseState.KIND_MUG:
		if _mug_shards.is_empty():
			_mug_shards = MugShards.load_all()
		var pieces: Array = _mug_shards.get(MugShards.mug_number(body.mesh_names[0]), [])
		for index: int in range(pieces.size()):
			out.append(_room.make_visual(pieces[index] as Mesh, "%s_piece_%d" % [body.prop_id, index]))
		return out
	for mesh_name: String in body.mesh_names:
		var visual: MeshInstance3D = _room.make_prop_visual(mesh_name)
		if visual != null:
			out.append(visual)
	return out


## The kettle hit something hard: it clangs, louder the harder it hit, and stays whole.
func _on_prop_knocked(prop_id: String, speed: float) -> void:
	var body: PropBody = _props.get(prop_id)
	if body == null or _tea_view == null:
		return
	kettle_clangs += 1
	_tea_view.play(&"kettle_clang", body.global_position, lerpf(KETTLE_CLANG_DB.x, KETTLE_CLANG_DB.y, clampf((speed - PropBody.KNOCK_SPEED) / 4.0, 0.0, 1.0)))


func _play_vase_break(at: Vector3) -> void:
	if _vase_sound_main == null:
		_vase_sound_main = AudioStreamPlayer3D.new()
		_vase_sound_main.name = "VaseBreakMain"
		_vase_sound_main.stream = VASE_BREAK_SOUND
		_vase_sound_main.unit_size = 3.5
		_vase_sound_main.max_distance = 22.0
		_world.add_child(_vase_sound_main)
	if _vase_sound_crisp == null:
		_vase_sound_crisp = AudioStreamPlayer3D.new()
		_vase_sound_crisp.name = "VaseBreakCrisp"
		_vase_sound_crisp.stream = VASE_BREAK_CRISP
		_vase_sound_crisp.unit_size = 3.5
		_vase_sound_crisp.max_distance = 22.0
		_world.add_child(_vase_sound_crisp)
	_vase_sound_main.global_position = at
	_vase_sound_main.volume_db = 0.0
	_vase_sound_main.pitch_scale = randf_range(1.16, 1.28)
	_vase_sound_main.play()
	_vase_sound_crisp.global_position = at
	_vase_sound_crisp.volume_db = 2.0
	_vase_sound_crisp.pitch_scale = randf_range(1.06, 1.18)
	_vase_sound_crisp.play()


func _play_key_sound(at: Vector3, stream: AudioStream, volume_db: float, pitch: float) -> void:
	if stream == null or _world == null:
		return
	if _key_sound == null:
		_key_sound = AudioStreamPlayer3D.new()
		_key_sound.name = "KeySound"
		_key_sound.unit_size = 2.5
		_key_sound.max_distance = 16.0
		_world.add_child(_key_sound)
	_key_sound.global_position = at
	_key_sound.stream = stream
	_key_sound.volume_db = volume_db
	_key_sound.pitch_scale = pitch
	_key_sound.play()


## Drops grandpa's antique brass key from inside the shattered ceramic vase with a metallic clink and pickup zone.
func _spawn_vase_key(at: Vector3, base_vel: Vector3) -> void:
	if _vase_key_body != null and is_instance_valid(_vase_key_body):
		return
	_vase_key_body = RigidBody3D.new()
	_vase_key_body.name = "GrandpaKey"
	_vase_key_body.mass = 0.14
	_vase_key_body.collision_layer = ClubhouseRoom.PHYSICS_PROPS
	_vase_key_body.collision_mask = ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_PROPS | ClubhouseRoom.PHYSICS_DOORWAY
	_vase_key_body.angular_damp = 2.2
	_vase_key_body.linear_damp = 0.8
	var surface: PhysicsMaterial = PhysicsMaterial.new()
	surface.friction = 0.75
	surface.bounce = 0.18
	_vase_key_body.physics_material_override = surface
	var col: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(0.15, 0.028, 0.065)
	col.shape = box
	_vase_key_body.add_child(col)
	var visual: MeshInstance3D = _room.make_prop_visual("Room_Prop_Key")
	if visual != null:
		# Subtle warm brass glint so the key stands out clearly among shards even under flashlight.
		var brass: StandardMaterial3D = StandardMaterial3D.new()
		brass.albedo_color = Color(0.92, 0.74, 0.30)
		brass.metallic = 0.55
		brass.roughness = 0.30
		brass.emission_enabled = true
		brass.emission = Color(0.88, 0.68, 0.24)
		brass.emission_energy_multiplier = 0.28
		for s: int in range(visual.mesh.get_surface_count()):
			visual.set_surface_override_material(s, brass)
		_vase_key_body.add_child(visual)
	_vase_key_zone = InteractZone.create(InteractZone.KIND_KEY, "crate", Vector3(0.42, 0.32, 0.42), Transform3D.IDENTITY)
	_vase_key_body.add_child(_vase_key_zone)
	_prop_holder.add_child(_vase_key_body)
	_vase_key_body.global_transform = Transform3D(Basis(Vector3.UP, 0.55), at + Vector3.UP * 0.06)
	if _net_props != null:
		_net_props.add("key", _vase_key_body)
		if mirror:
			_vase_key_body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
			_vase_key_body.freeze = true
	_vase_key_body.linear_velocity = base_vel * 0.25 + Vector3(0.0, 0.85, 0.0)
	_vase_key_body.angular_velocity = Vector3(1.5, 4.5, 2.0)
	get_tree().create_timer(0.28).timeout.connect(func() -> void:
		if _vase_key_body != null and is_instance_valid(_vase_key_body) and not _has_crate_key:
			_play_key_sound(_vase_key_body.global_position, KEY_CLINK_SOUND, -1.5, 1.55))


func _on_seat_taken(seat_id: String, participant: int) -> void:
	var player: PlayerController = _participants.get(participant)
	if player != null:
		player.sit(_room.seat_transform(seat_id), _room.table_center().y)
	if participant == _me and _autotest_dir.is_empty() and (_night == null or not _night.is_running()):
		_stretch_due = -1.0
		_rally_friends_to_seats()
	if participant == _me and (_autotest_dir.is_empty() or _test_real_seat) and (_night == null or not _night.is_running()) \
			and _cards_on_table():
		_enter_focus()


## The cards (or their box) are on the table: whoever sits down looks at them at once.
func _cards_on_table() -> bool:
	return _card_table != null and _card_table.is_prepared() and (_card_table.is_open() or _card_table.box_on_table())


## [E] or [Esc] at the cards: up from the table in one step.
func _get_up() -> void:
	_leave_focus()
	_state.request_stand(_me)


func _on_seat_left(_seat_id: String, participant: int) -> void:
	var player: PlayerController = _participants.get(participant)
	if player != null:
		player.stand()
	if participant == _me and _autotest_dir.is_empty() and _card_rules == null and (_night == null or not _night.is_running()):
		_stretch_due = _life_rng.randf_range(0.8, 1.8)


# --------------------------------------------------------------------------------------------
# A network game
# --------------------------------------------------------------------------------------------
# New things in the clubhouse work for all players by themselves when they ask through `ClubhouseState.request_*`.
# What this scene changes on its own goes through `_ask` (a joined player's wish) and `_tell` (the host's word),
# and `net_in` does it on the other side.

func _build_net() -> void:
	_net = NetGame.new()
	_net.name = "NetGame"
	add_child(_net)
	_state.networked = true
	_state.me = _me
	_net.own_pose = _own_pose
	_net.pose_came.connect(_on_pose_came)
	_net_props = NetProps.new()
	for definition: Dictionary in _room.prop_definitions():
		var body: PropBody = _props.get(String(definition["id"]))
		if body != null:
			_net_props.add(body.prop_id, body)
			if mirror:
				body.set_mirror()
	_net.add_stream(&"props", _net_props.pack, _net_props.show)
	for participant: int in _participants:
		if participant != _me:
			_torches[participant] = _make_torch(_participants[participant])
			var phone: RemotePhone = RemotePhone.new()
			phone.name = "Phone_%d" % participant
			_world.add_child(phone)
			phone.setup(_participants[participant])
			_phones[participant] = phone
			var tag: NameTag = NameTag.new()
			tag.name = "NameTag_%d" % participant
			_world.add_child(tag)
			tag.setup(_participants[participant], Net.name_of(participant))
			_name_tags[participant] = tag
	_net.add_part(&"state", _state)
	_net.add_part(&"table", _card_table)
	_net.add_part(&"game", self)
	_build_net_night()
	Net.player_left.connect(_on_player_left)
	Net.ended.connect(_on_net_ended)
	Net.game_starting.connect(_on_net_again)
	Net.attach()
	if mirror:
		net_out.emit(&"here", [], 0)


## The one who created the game started another round.
func _on_net_again(mode: int) -> void:
	_net.close()
	EveningStart.mode = mode as EveningStart.Mode
	App.go_to(App.CLUBHOUSE_SCENE)


## The night and the fight: the host's run, the others' are mirrors (`multiplayer_contract.md`, C and D).
func _build_net_night() -> void:
	_night.no_friends = true
	_night.others = _participants.size() - 1
	_night.key_state = func() -> int:
		if _has_crate_key:
			return NightTurn.Key.TAKEN
		return NightTurn.Key.LIES if _vase_key_body != null else NightTurn.Key.HIDDEN
	_net.add_part(&"night", _night)
	_net.add_part(&"yard", _yard)
	_net.add_stream(&"dead", _yard.pack_dead, _yard.show_dead)
	for key: String in _boards:
		_net.add_part(StringName("boards_" + key), _boards[key])
	if _crate != null:
		_net.add_part(&"crate", _crate)
	_net.add_part(&"police", _police)
	_net.add_part(&"gun", _gun)
	_net.add_part(&"fight", _fight)
	_fight.networked = true
	_fight.set_players(_participants, _me)
	_fight.start_asked.connect(func() -> void:
		if not _fight.running:
			_start_evening_fight(false))


## On a joined player's computer the host does it: sends the wish and returns true.
func _ask(what: StringName, args: Array = []) -> bool:
	if not mirror:
		return false
	net_out.emit(what, args, 0)
	return true


## The host's word to the others.
func _tell(what: StringName, args: Array) -> void:
	if _net != null and not mirror:
		net_out.emit(what, args, 0)


func net_in(what: StringName, args: Array, from: int) -> void:
	if mirror:
		_hear_host(what, args)
	else:
		_hear_wish(what, args, from)


## Host: a joined player wants something.
func _hear_wish(what: StringName, args: Array, from: int) -> void:
	match what:
		&"here":
			_net_props.send_all()
		&"station":
			_give_station(args[0], from)
		&"station_free":
			_station_freed(args[0], from)
		&"door":
			toggle_door()
		&"gate":
			toggle_gate()
		&"lock_door":
			lock_door()
		&"unlock_door":
			unlock_door()
		&"take_key":
			if not _has_crate_key and _vase_key_body != null:
				_tell(&"take_key", [from])
				_pocket_crate_key(from)
		&"pc":
			_hear_pc(args[0])
			net_out.emit(&"pc", args, from)
		&"sms":
			_pass_text(from, args[0], args[1])


## A joined player's computer: this has happened.
func _hear_host(what: StringName, args: Array) -> void:
	match what:
		&"station":
			_take_station(args[0], args[1])
		&"station_free":
			_station_freed(args[0], args[1])
		&"door":
			if bool(args[0]):
				_yard.ensure_evening_yard(_state.stove_lit, _evening_window_light(), _state.power)
			_door_user_open = args[0]
		&"gate":
			_swing_gate(args[0])
		&"lock":
			if bool(args[0]):
				_door_user_open = true
			_play_door(&"lock")
		&"take_key":
			_pocket_crate_key(args[0])
		&"pc":
			_hear_pc(args[0])
		&"sms":
			_phone.device.os.messages.receive(args[0], args[1], args[2])
		&"night_message":
			var story: Dictionary = NetStory.night_message(_me)
			_night_thread = String(story["thread"])
			_mum_posted = true
			_phone.device.os.messages.post(String(story["thread"]), String(story["role"]), String(story["text"]), String(story["next"]))


func _hear_pc(on: bool) -> void:
	if _pc != null:
		_pc_told = true
		_pc.set_power(on)
		_pc_told = false


## Where this computer's player is, for the others.
func _own_pose() -> Array:
	var flags: int = 0
	if torch_on():
		flags |= POSE_TORCH
	if not _player.is_first_person():
		flags |= POSE_THIRD_PERSON
	if looking_out_front():
		flags |= POSE_LOOKS_OUT
	if _phone.is_up():
		flags |= POSE_PHONE
	if _gun != null and _gun.has_gun and _gun.aiming:
		flags |= POSE_AIMS
	return _player.pose() + [flags]


func _on_pose_came(participant: int, pose: Array, at_once: bool) -> void:
	var other: PlayerController = _participants.get(participant)
	if other == null or other == _player:
		return
	other.visible = true
	other.show_pose(pose[0], pose[1], pose[2], pose[3], at_once)
	var flags: int = pose[4]
	_pose_flags[participant] = flags
	other.set_remote_view((flags & POSE_THIRD_PERSON) == 0)
	var torch: SpotLight3D = _torches.get(participant)
	if torch != null:
		torch.visible = (flags & POSE_TORCH) != 0
	if _phones.has(participant):
		_phones[participant].set_up((flags & POSE_PHONE) != 0)
	var outside: bool = _is_outside(other)
	if bool(_yard_lit.get(participant, false)) != outside:
		_yard_lit[participant] = outside
		NightYard.set_yard_lit(other.rig, outside)


## A player is gone: their hands, chair and place at a machine are free, the evening goes on.
func _on_player_left(participant: int) -> void:
	var other: PlayerController = _participants.get(participant)
	if other == null or participant == _me:
		return
	if _cards_host != null:
		_cards_host.participant_left(participant)
	_card_table.participant_left(participant)            # their hand is played on
	_night.forget_player(participant)
	_fight.drop_player(participant)
	_state.forget(participant)
	for place: StringName in _station_users.keys():
		_station_freed(place, participant)
	_show_notice("Hráč %s se odpojil." % other.appearance.display_name)
	_net.forget(participant)
	_pose_flags.erase(participant)
	_torches.erase(participant)
	if _phones.has(participant):
		_phones[participant].queue_free()
		_phones.erase(participant)
		_name_tags[participant].queue_free()
		_name_tags.erase(participant)
	_participants.erase(participant)
	other.queue_free()


## The connection is lost or whoever created the game has left: back to the menu, which says why.
func _on_net_ended(reason: String) -> void:
	NetLobby.last_words = reason
	App.go_to(App.TITLE_SCENE)


func _to_menu() -> void:
	Net.leave()
	App.go_to(App.TITLE_SCENE)


# --------------------------------------------------------------------------------------------
# Autotest
# --------------------------------------------------------------------------------------------

func _take_menu_shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await _seconds(2.0)
	GameSettings.set_value(GameSettings.KEY_SHOW_FPS, true)
	App.apply_settings()
	await _seconds(1.2)
	await _window_shot(dir.path_join("game_fps.png"))
	_set_menu_open(true)
	await _window_shot(dir.path_join("pause_menu.png"))
	_show_settings(true)
	await _window_shot(dir.path_join("pause_settings.png"))
	print("MENU_SHOTS_OK")
	get_tree().quit(0)


func _window_shot(path: String) -> void:
	await _frames(4)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)


func _fit_test_view() -> void:
	var window_size: Vector2 = Vector2(get_window().size)
	var factor: float = minf(window_size.x / float(TEST_SIZE.x), window_size.y / float(TEST_SIZE.y))
	_container.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_container.size = Vector2(TEST_SIZE)
	_container.scale = Vector2(factor, factor)


func _frames(count: int) -> void:
	for _i: int in range(count):
		await get_tree().process_frame


## For test runs: it ends at the moment of a frame when a key press comes, right before the physics. What a test does then
## meets what a player meets (a thing put down from a timer stood well, one put down with a key sprang back to the hands).
func _seconds(duration: float) -> void:
	await get_tree().create_timer(duration).timeout
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw


func _physics_frames(count: int) -> void:
	for _i: int in range(count):
		await get_tree().physics_frame


## Saves the 3D view in Full HD and, with `with_hud`, the whole window (crosshair and prompt) as `<name>_hud.png`.
func _shot(shot_name: String, with_hud: bool = false) -> void:
	await _frames(4)
	await RenderingServer.frame_post_draw
	_world.get_texture().get_image().save_png(_autotest_dir.path_join("%s.png" % shot_name))
	if with_hud:
		get_viewport().get_texture().get_image().save_png(_autotest_dir.path_join("%s_hud.png" % shot_name))


## Stand the player at `distance` from `target` on the side of `from_direction` and look at the target.
func _stand_and_look(target: Vector3, from_direction: Vector3, distance: float) -> void:
	var flat: Vector3 = Vector3(from_direction.x, 0.0, from_direction.z).normalized()
	_move_player(Vector3(target.x, 0.0, target.z) + flat * distance, -flat)
	await _physics_frames(3)
	_player.look_at_point(target)
	_bring_carried()
	await _physics_frames(3)


## Test helper: put the player somewhere else; what they carry comes along instead of being torn from their hands.
func _move_player(floor_point: Vector3, facing: Vector3) -> void:
	_player.place_at(floor_point, facing)
	_bring_carried()


func _bring_carried() -> void:
	var held: PropBody = _props.get(_state.held_prop(_player.participant_id))
	if held != null:
		held.bring_along()


func _lowest_hand_bone(rig: CharacterRig) -> float:
	var skeleton: Skeleton3D = rig.get_skeleton()
	var measured: Array[float] = []
	var measure: Callable = func() -> void:
		var lowest: float = INF
		for bone: int in range(skeleton.get_bone_count()):
			var bone_name: String = skeleton.get_bone_name(bone)
			var is_hand: bool = false
			for part: String in ["Hand", "Thumb", "Index", "Middle", "Ring", "Little"]:
				is_hand = is_hand or bone_name.contains(part)
			if is_hand:
				lowest = minf(lowest, (skeleton.global_transform * skeleton.get_bone_global_pose(bone)).origin.y)
		measured.append(lowest)
	skeleton.skeleton_updated.connect(measure, CONNECT_ONE_SHOT)
	for _frame: int in range(30):
		if not measured.is_empty():
			break
		await get_tree().process_frame
	if skeleton.skeleton_updated.is_connected(measure):
		skeleton.skeleton_updated.disconnect(measure)
	return measured[0] if not measured.is_empty() else INF


## Test helper: use a thing on the card table the way the mouse would. A view ray through the middle
## of the target has to find that same target; a miss is counted.
func _table_use(target: Dictionary) -> bool:
	if target.is_empty():
		return false
	var camera: Camera3D = _player.active_camera()
	var pixel: Vector2 = camera.unproject_position(_aim_of(target))
	var found: Dictionary = _card_table.pick(camera.project_ray_origin(pixel), camera.project_ray_normal(pixel))
	if found.is_empty() or String(found["kind"]) != String(target["kind"]) \
			or int(found.get("seat", -1)) != int(target.get("seat", -1)) or int(found.get("slot", -1)) != int(target.get("slot", -1)):
		_pick_misses += 1
	_check_outline(target, camera.project_ray_origin(pixel), camera.project_ray_normal(pixel))
	return _card_table.activate(target)


## Test helper: the pointer on `target` (view ray in) puts the hover outline exactly on the nodes the
## target stands for; counts `_outline_misses` otherwise. The hover is cleared again, so the pictures
## stay as they were.
func _check_outline(target: Dictionary, origin: Vector3, direction: Vector3) -> void:
	_outline_checks += 1
	_card_table.hover_ray(origin, direction)
	var expected: Array[Node3D] = _card_table.nodes_of(target)
	if expected.is_empty() or _card_table.hover_outlined() != expected:
		_outline_misses += 1
		if _outline_misses <= 3:
			print("OUTLINE_MISS kind %s seat %d slot %d" % [target.get("kind", ""), int(target.get("seat", -1)), int(target.get("slot", -1))])
	_card_table.clear_hover()


## Test helper: a picture with the pointer on `target` (its hover outline), then the hover goes away.
func _hover_shot(target: Dictionary, shot_name: String) -> void:
	if target.is_empty():
		_outline_misses += 1
		print("OUTLINE_MISS no target for %s" % shot_name)
		return
	var camera: Camera3D = _player.active_camera()
	var pixel: Vector2 = camera.unproject_position(_aim_of(target))
	_card_table.hover_ray(camera.project_ray_origin(pixel), camera.project_ray_normal(pixel))
	await _shot(shot_name)
	_card_table.clear_hover()


## Test (F4 of the v10 play test): a marked card stays recognisable under the pointer. Marked cards lie
## higher than the rest of the row; with the pointer on a marked card, what the pointer changes in the
## picture is in the mark's colours (more blue than red), not in the pointer's orange, and it changes
## enough to be seen.
func _marked_under_pointer(me: int, slots: Array, out: Dictionary) -> PackedStringArray:
	const LIFT_LEAST: float = 0.012         # a lift that shows from the seat
	const CHANGED_LEAST: int = 20           # pixels the pointer has to change on the marked card
	var problems: PackedStringArray = PackedStringArray()
	var named: Array[int] = []
	for slot_value: Variant in slots:
		named.append(int(slot_value))
	var card: Node3D = _card_table.nodes_of({"kind": "slot", "seat": me, "slot": named[0]})[0]
	var plain_y: float = INF
	for slot: int in range(_card_table.rules.row_size(me)):
		if not named.has(slot):
			plain_y = minf(plain_y, _card_table.nodes_of({"kind": "slot", "seat": me, "slot": slot})[0].global_position.y)
	var lift: float = card.global_position.y - plain_y
	out["marked_lift_m"] = snappedf(lift, 0.0001)
	if lift < LIFT_LEAST:
		problems.append("a marked card lies %.4f m above the unmarked ones (at least %.3f)" % [lift, LIFT_LEAST])
	var camera: Camera3D = _player.active_camera()
	var pixel: Vector2 = camera.unproject_position(_aim_of(_markable(me, named[0])))
	_card_table.clear_hover()
	var without_pointer: Image = await _world_picture()
	_card_table.hover_ray(camera.project_ray_origin(pixel), camera.project_ray_normal(pixel))
	var with_pointer: Image = await _world_picture()
	_card_table.clear_hover()
	var box: Rect2 = Rect2(camera.unproject_position(card.global_position), Vector2.ZERO)
	for corner: Vector2 in _screen_quad(camera, card.global_transform, CardArt.CARD_SIZE * 0.5):
		box = box.expand(corner)
	box = box.grow(12.0).intersection(Rect2(Vector2.ZERO, Vector2(with_pointer.get_size())))
	var changed: int = 0
	var blue_over_red: float = 0.0
	for y: int in range(int(box.position.y), int(box.end.y)):
		for x: int in range(int(box.position.x), int(box.end.x)):
			var now: Color = with_pointer.get_pixel(x, y)
			var before: Color = without_pointer.get_pixel(x, y)
			if absf(now.r - before.r) + absf(now.g - before.g) + absf(now.b - before.b) > 0.3:
				changed += 1
				blue_over_red += now.b - now.r
	var mean: float = blue_over_red / float(maxi(changed, 1))
	out["marked_hover_px"] = changed
	out["marked_hover_blue_over_red"] = snappedf(mean, 0.001)
	if changed < CHANGED_LEAST:
		problems.append("the pointer on a marked card does not show (%d pixels change)" % changed)
	elif mean <= 0.0:
		problems.append("the pointer on a marked card shows in its own orange, not in the mark's colour (blue over red %.3f)" % mean)
	return problems

## Test helper: where the pointer goes on a table target (a row card: the part of it that shows).
func _aim_of(target: Dictionary) -> Vector3:
	return target.get("aim", target["pos"])


func _table_do(command: Dictionary) -> bool:
	return _table_use(_card_table.target_for(command))


## Test helper: right click on a thing on the card table, with the same view-ray check as `_table_use`.
func _table_mark(target: Dictionary) -> bool:
	if target.is_empty():
		return false
	var camera: Camera3D = _player.active_camera()
	var pixel: Vector2 = camera.unproject_position(_aim_of(target))
	var found: Dictionary = _card_table.pick(camera.project_ray_origin(pixel), camera.project_ray_normal(pixel))
	if found.is_empty() or int(found.get("seat", -1)) != int(target.get("seat", -1)) or int(found.get("slot", -1)) != int(target.get("slot", -1)):
		_pick_misses += 1
	_check_outline(target, camera.project_ray_origin(pixel), camera.project_ray_normal(pixel))
	return _card_table.secondary(target)


## The clickable own card in `slot` that can be marked for a swap of several cards, or {}.
func _markable(seat: int, slot: int) -> Dictionary:
	for target: Dictionary in _card_table.targets():
		if String(target.get("alt", "")) == "mark" and int(target["seat"]) == seat and int(target["slot"]) == slot:
			return target
	return {}


## Test rig: two cards of one high rank go into two own cards the local brain knows, and a low card
## onto the discard pile, so the local seat has a certain swap of several cards to make. Cards are
## exchanged with cards from the deck, so every card still exists once. Returns the rank used, or 0.
func _rig_pair(rules: CardGameRules, brain: CardGameAI, me: int) -> int:
	var slots: Array[int] = []
	for slot: int in range(rules.row_size(me)):
		if brain.believed(me, slot) != CardDeck.NO_CARD and slots.size() < 2:
			slots.append(slot)
	for slot: int in range(rules.row_size(me)):
		if not slots.has(slot) and slots.size() < 2:
			slots.append(slot)
	for wanted: int in [13, 12, 11, 10]:
		var found: Array[int] = []
		for index: int in range(rules._deck.size()):
			if CardDeck.rank(rules._deck[index]) == wanted and found.size() < 2:
				found.append(index)
		if found.size() < 2:
			continue
		for pair: int in range(2):
			var card: int = rules._deck[found[pair]]
			rules._deck[found[pair]] = rules._slots[me][slots[pair]]
			rules._slots[me][slots[pair]] = card
			brain.learn({"type": "peek", "seat": me, "owner": me, "slot": slots[pair], "card": card})
		for index: int in range(rules._deck.size()):
			if CardDeck.value(rules._deck[index]) <= 1:
				var low: int = rules._deck[index]
				rules._deck[index] = rules._discard[rules._discard.size() - 1]
				rules._discard[rules._discard.size() - 1] = low
				break
		_card_table._refresh_piles()
		_refresh_faces()
		return wanted
	return 0


## Test rig: every card that rests in a row shows what the rules say (after the test moved cards).
func _refresh_faces() -> void:
	for row: Array in _card_table._cards:
		for card: Variant in row:
			if card != null:
				(card as MeshInstance3D).mesh = CardArt.card_mesh(_card_table._resting_face(card as MeshInstance3D))


## Test rig: finds a card of `rank` outside the row of `me`, puts `give` in its place and returns it.
func _trade_for_rank(rules: CardGameRules, me: int, rank: int, give: int) -> int:
	for index: int in range(rules._deck.size()):
		if CardDeck.rank(rules._deck[index]) == rank:
			var from_deck: int = rules._deck[index]
			rules._deck[index] = give
			return from_deck
	for index: int in range(rules._discard.size()):
		if CardDeck.rank(rules._discard[index]) == rank:
			var from_discard: int = rules._discard[index]
			rules._discard[index] = give
			return from_discard
	for seat: int in range(rules.seat_count):
		if seat == me:
			continue
		for slot: int in range(rules.row_size(seat)):
			if CardDeck.rank(rules._slots[seat][slot]) == rank:
				var from_row: int = rules._slots[seat][slot]
				rules._slots[seat][slot] = give
				return from_row
	return CardDeck.NO_CARD


## Test rig: the local row of four becomes two 12s and two 13s. Each card changes places with the
## card that was there, so every card still exists once. False when the row is not four cards long.
func _rig_storm(rules: CardGameRules, me: int) -> bool:
	if rules.row_size(me) != CardGameRules.STORM_HAND.size():
		return false
	for slot: int in range(rules.row_size(me)):
		var wanted: int = CardGameRules.STORM_HAND[slot]
		if CardDeck.rank(rules._slots[me][slot]) == wanted:
			continue
		var found: int = CardDeck.NO_CARD
		for later: int in range(slot + 1, rules.row_size(me)):
			if found == CardDeck.NO_CARD and CardDeck.rank(rules._slots[me][later]) == wanted:
				found = rules._slots[me][later]
				rules._slots[me][later] = rules._slots[me][slot]
		if found == CardDeck.NO_CARD:
			found = _trade_for_rank(rules, me, wanted, rules._slots[me][slot])
		if found == CardDeck.NO_CARD:
			return false
		rules._slots[me][slot] = found
	_card_table._refresh_piles()
	_refresh_faces()
	return true


## A second game of one round, for the two rules a normal game seldom shows. The local seat rings;
## when the cards are to be turned over the test gives it two 12s and two 13s, and before the score
## is written one friend gets a total that lands exactly on 100. Returns what went wrong.
func _play_storm_round(rules: CardGameRules, me: int, out: Dictionary) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	rules.config["end_score"] = int(CardGameRules.DEFAULT_CONFIG["end_score"])
	_set_friends_calling(false)
	_card_table.pace = 8.0
	var lucky: int = (me + 1) % rules.seat_count
	var rigged: bool = false
	var deadline: int = Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < deadline and problems.is_empty():
		match rules.phase:
			CardGameRules.Phase.BOXED:
				_table_do({"cmd": "shuffle"})
			CardGameRules.Phase.DEAL:
				_table_do({"cmd": "deal"})
			CardGameRules.Phase.PEEK:
				if rules.peeks_left(me) > 0:
					_table_do({"cmd": "peek", "slot": rules.peeks_left(me) - 1})
			CardGameRules.Phase.PLAY:
				if rules.current_seat == me:
					match rules.step:
						CardGameRules.Step.CHOOSE:
							_table_do({"cmd": "call"} if rules.caller == -1 else {"cmd": "draw"})
						CardGameRules.Step.HOLD_DECK:
							_table_do({"cmd": "discard"})
						CardGameRules.Step.POWER:
							_card_table.secondary()
			CardGameRules.Phase.REVEAL:
				if not rigged:
					rigged = true
					if not _rig_storm(rules, me):
						problems.append("storm round: the local row could not be made two 12s and two 13s (%d cards)" % rules.row_size(me))
				for slot: int in range(rules.row_size(me)):
					if not rules.is_revealed(me, slot):
						_table_do({"cmd": "reveal", "slot": slot})
						break
			CardGameRules.Phase.SCORE:
				_card_table.pace = 1.0
				await _seconds(0.6)
				var status: String = _card_table.status_text()
				out["card_storm_scores"] = rules.round_scores.duplicate()
				if rules.storm_seat != me or rules.caller != me:
					problems.append("storm round: the rules did not see the hand of two 12s and two 13s (storm seat %d, caller %d)" % [rules.storm_seat, rules.caller])
				for seat: int in range(rules.seat_count):
					var wanted_score: int = 0 if seat == me else int(rules.config["storm_others"])
					if rules.round_scores[seat] != wanted_score:
						problems.append("storm round: seat %d scores %d, not %d" % [seat, rules.round_scores[seat], wanted_score])
				if not status.begins_with("Bouřka!") or not status.contains(_card_table.seat_name(me)):
					problems.append("storm round: the status line does not name the hand ('%s')" % status)
				problems.append_array(_table_matches_rules(rules))
				await _shot("p_storm_revealed", true)
				# One friend stands at 50 before this round: 50 and 50 is exactly 100.
				rules.totals[lucky] = int(rules.config["drop_at"]) - rules.round_scores[lucky]
				if not _table_do({"cmd": "write_score"}):
					problems.append("storm round: the score could not be written")
				await _seconds(0.6)
				status = _card_table.status_text()
				out["card_storm_totals"] = rules.totals.duplicate()
				if rules.totals[lucky] != int(rules.config["drop_to"]) or rules.phase != CardGameRules.Phase.ROUND_DONE:
					problems.append("storm round: a total of exactly 100 did not drop to 50 (total %d, phase %d)" % [rules.totals[lucky], rules.phase])
				if not status.begins_with("Přesně 100") or not status.contains(_card_table.seat_name(lucky)):
					problems.append("storm round: the status line does not tell about the drop to 50 ('%s')" % status)
				await _shot("p_storm_score", true)
				await _test_zoom(_card_table._pad.global_position, 3)
				await _shot("p_storm_score_zoom_pad")
				await _test_zoom(_card_table._pad.global_position, -3)
				_set_friends_calling(true)
				return problems
		await _seconds(0.04)
	if problems.is_empty():
		problems.append("the storm round did not reach its score (phase %d)" % rules.phase)
	_set_friends_calling(true)
	return problems


## Test (A2-F3): a round in which the local seat names unequal cards on purpose until its row is
## VERY_LONG_ROW cards long (random play makes rows of up to 19). At the next own turn, with a card in
## the hand, every own card must be found and outlined by a view ray through the part of it that shows,
## and the row must stay on the table, clear of the other things. Then the local seat rings and the
## round is played out.
func _play_long_row_round(rules: CardGameRules, me: int, out: Dictionary) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	_set_friends_calling(false)
	_card_table.pace = 8.0
	var misses_before: int = _pick_misses
	var outline_before: int = _outline_misses
	var checked: bool = false
	var scored: bool = false
	var deadline: int = Time.get_ticks_msec() + 120000
	while Time.get_ticks_msec() < deadline and problems.is_empty() and not scored:
		match rules.phase:
			CardGameRules.Phase.BOXED:
				_table_do({"cmd": "shuffle"})
			CardGameRules.Phase.DEAL:
				_table_do({"cmd": "deal"})
			CardGameRules.Phase.PEEK:
				if rules.peeks_left(me) > 0:
					_table_do({"cmd": "peek", "slot": rules.peeks_left(me) - 1})
			CardGameRules.Phase.PLAY:
				if rules.current_seat == me:
					match rules.step:
						CardGameRules.Step.CHOOSE:
							_table_do({"cmd": "call"} if checked and rules.caller == -1 else {"cmd": "draw"})
						CardGameRules.Step.HOLD_DECK:
							if rules.row_size(me) >= VERY_LONG_ROW and not checked:
								checked = true
								problems.append_array(await _long_row_problems(rules, me, out))
								_table_do({"cmd": "discard"})
							elif rules.row_size(me) < VERY_LONG_ROW:
								# Three wrong cards while the deck has a card left: a penalty card comes too.
								var with_penalty: bool = rules.row_size(me) + 2 <= VERY_LONG_ROW and rules.deck_count() > 0
								var unequal: Array = _unequal_set(rules, me, 3 if with_penalty else 2)
								if unequal.is_empty():
									unequal = _unequal_set(rules, me, 2)
								if unequal.is_empty():
									_table_do({"cmd": "discard"})
								else:
									for slot_value: Variant in unequal:
										if not _table_mark(_markable(me, int(slot_value))):
											problems.append("very long row: own card %d could not be marked" % int(slot_value))
									if not _table_do({"cmd": "swap_many", "slots": unequal}):
										problems.append("very long row: the set %s could not be named (%s)" % [str(unequal), rules.last_error])
							else:
								_table_do({"cmd": "discard"})
						CardGameRules.Step.POWER:
							_card_table.secondary()
			CardGameRules.Phase.REVEAL:
				if not checked:
					problems.append("very long row: the round ended with the row at %d cards (deck %d)" % [rules.row_size(me), rules.deck_count()])
				for slot: int in range(rules.row_size(me)):
					if not rules.is_revealed(me, slot):
						_table_do({"cmd": "reveal", "slot": slot})
						break
			CardGameRules.Phase.SCORE:
				if not _table_do({"cmd": "write_score"}):
					problems.append("very long row: the score could not be written")
				await _seconds(0.6)
				scored = true
		await _seconds(0.04)
	if not scored and problems.is_empty():
		problems.append("very long row: the round did not reach its score (phase %d)" % rules.phase)
	if _pick_misses > misses_before:
		problems.append("very long row: %d clicks did not find the card they aimed at" % (_pick_misses - misses_before))
	if _outline_misses > outline_before:
		problems.append("very long row: %d times the hover outline was not on the card under the pointer" % (_outline_misses - outline_before))
	_set_friends_calling(true)
	return problems


## Test helper for the very long row, at an own turn with a card in the hand (then every own card is a
## target): rules and table agree, the row stays on the table, and a view ray through the part of each
## card that shows finds that card. Reports the narrowest part that shows, in pixels of a 1080-line view.
func _long_row_problems(rules: CardGameRules, me: int, out: Dictionary) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	_card_table.pace = 1.0
	await _seconds(CardTable.MOVE_SEC + 0.3)
	problems.append_array(_table_matches_rules(rules))
	problems.append_array(_table_layout_problems("very long row"))
	var count: int = rules.row_size(me)
	out["card_very_long_row"] = count
	var camera: Camera3D = _player.active_camera()
	var screen: Rect2 = camera.get_viewport().get_visible_rect()
	var row_step: float = _card_table._row_step(me)
	var across: Vector3 = _card_table._right_of(_card_table._seats[me]["dir"])
	var narrowest: float = INF
	for slot: int in range(count):
		var target: Dictionary = {}
		for candidate: Dictionary in _card_table.targets():
			if String(candidate.get("kind", "")) == "slot" and int(candidate["seat"]) == me and int(candidate["slot"]) == slot:
				target = candidate
				break
		if target.is_empty():
			problems.append("very long row: own card %d is no target while a card is in the hand" % slot)
			continue
		var aim: Vector3 = _aim_of(target)
		var pixel: Vector2 = camera.unproject_position(aim)
		if not screen.has_point(pixel):
			problems.append("very long row: own card %d is off the screen (%s)" % [slot, pixel])
			continue
		var found: Dictionary = _card_table.pick(camera.project_ray_origin(pixel), camera.project_ray_normal(pixel))
		if String(found.get("kind", "")) != "slot" or int(found.get("seat", -1)) != me or int(found.get("slot", -1)) != slot:
			problems.append("very long row: a click on the part of own card %d that shows finds %s %d" \
					% [slot, found.get("kind", "nothing"), int(found.get("slot", -1))])
		_check_outline(target, camera.project_ray_origin(pixel), camera.project_ray_normal(pixel))
		var shown: float = CardArt.CARD_SIZE.x if slot == count - 1 else minf(row_step, CardArt.CARD_SIZE.x)
		var half_shown: Vector3 = across * (shown * 0.5)
		narrowest = minf(narrowest, camera.unproject_position(aim + half_shown).distance_to(camera.unproject_position(aim - half_shown)))
	out["card_very_long_strip_px"] = snappedf(narrowest * 1080.0 / screen.size.y, 0.1)
	await _shot("29_very_long_row", true)
	var middle: Vector3 = (_card_table._slot_pos(me, 0) + _card_table._slot_pos(me, count - 1)) * 0.5
	await _test_zoom(middle, 3)
	await _shot("29_very_long_row_zoom")
	await _test_zoom(middle, -3)
	_card_table.pace = 8.0
	return problems


## `count` own cards (2 or 3) that are not all of one rank (the test reads the rules, so the set is
## sure to fail), or [].
func _unequal_set(rules: CardGameRules, me: int, count: int) -> Array:
	for slot: int in range(1, rules.row_size(me)):
		if CardDeck.rank(rules._slots[me][slot]) != CardDeck.rank(rules._slots[me][0]):
			var named: Array = [0, slot]
			for third: int in range(1, rules.row_size(me)):
				if named.size() < count and third != slot:
					named.append(third)
			return named if named.size() == count else []
	return []


## Test rig: the friends stop (or start again) calling the end of the round, so a round lasts long
## enough for the local row to grow. Their commands still go through the rules as usual.
func _set_friends_calling(allowed: bool) -> void:
	for seat: Dictionary in _card_table._seats:
		var friend: CardGameAI = seat.get("brain")
		if friend == null:
			continue
		if not allowed:
			seat["saved_call_at"] = friend.profile["call_at"]
			friend.profile["call_at"] = -1000
		elif seat.has("saved_call_at"):
			friend.profile["call_at"] = seat["saved_call_at"]
			seat.erase("saved_call_at")


## Test helper: the local seat draws a card of `rank` (put on top of the deck for the test), discards
## it and uses its power, all through the same click targets as the mouse. Returns what went wrong, or "".
func _test_power(rules: CardGameRules, me: int, rank: int) -> String:
	var found: int = -1
	for index: int in range(rules._deck.size()):
		if CardDeck.rank(rules._deck[index]) == rank:
			found = index
	if found == -1:
		return "power test: no %d left in the deck" % rank
	var top: int = rules._deck.size() - 1
	var card: int = rules._deck[found]
	rules._deck[found] = rules._deck[top]
	rules._deck[top] = card
	var power: CardDeck.Power = CardDeck.power(card)
	var word: String = CardTable.POWER_WORDS[power]
	var pace: float = _card_table.pace
	_card_table.pace = 1.0
	if not _table_do({"cmd": "draw"}):
		return "power test %d: the card could not be drawn (%s)" % [rank, rules.last_error]
	await _seconds(0.7)
	var pile: Dictionary = _card_table.target_for({"cmd": "discard"})
	if not _card_table.status_text().begins_with(word) or pile.is_empty() or not String(pile["text"]).contains("sílu"):
		return "power test %d: the game does not say that the held card has a power ('%s')" % [rank, _card_table.status_text()]
	await _shot("k_power_%d_held" % rank, true)
	if not _table_use(pile) or rules.step != CardGameRules.Step.POWER or rules.pending_power != power:
		return "power test %d: discarding the card did not start its power (%s)" % [rank, rules.last_error]
	await _seconds(0.6)
	if not _card_table.status_text().begins_with(word):
		return "power test %d: the status line does not name the power ('%s')" % [rank, _card_table.status_text()]
	var other: int = (me + 1) % rules.seat_count
	if power == CardDeck.Power.SWAP:
		var mine: int = rules._slots[me][0]
		var theirs: int = rules._slots[other][0]
		for target: Dictionary in _card_table.targets():
			if String(target.get("act", "")) == "select" and int(target["slot"]) == 0:
				_table_use(target)
		if not _table_do({"cmd": "power_swap", "slot": 0, "target": other, "target_slot": 0}) \
				or rules._slots[me][0] != theirs or rules._slots[other][0] != mine:
			return "power test %d: the two cards were not swapped (%s)" % [rank, rules.last_error]
		await _seconds(0.75)
	else:
		var peeked_seat: int = me if power == CardDeck.Power.PEEK_OWN else other
		var peeked_slot: int = -1
		for slot: int in range(rules.row_size(peeked_seat)):
			if not rules.is_revealed(peeked_seat, slot):
				if peeked_slot == -1:
					peeked_slot = slot
			elif not _card_table.target_for({"cmd": "power_peek", "target": peeked_seat, "slot": slot}).is_empty():
				return "power test %d: a card that lies face up can be looked at" % rank
		if peeked_slot == -1:
			return "power test %d: seat %d has no card face down" % [rank, peeked_seat]
		if not _table_do({"cmd": "power_peek", "target": peeked_seat, "slot": peeked_slot}):
			return "power test %d: the card could not be looked at (%s)" % [rank, rules.last_error]
		await _seconds(0.75)
		if (_card_table._cards[peeked_seat][peeked_slot] as MeshInstance3D).mesh != CardArt.card_mesh(rules._slots[peeked_seat][peeked_slot]):
			return "power test %d: the card looked at does not show its face" % rank
	await _shot("k_power_%d_used" % rank, true)
	if rules.phase == CardGameRules.Phase.PLAY and rules.current_seat == me and rules.step == CardGameRules.Step.POWER:
		return "power test %d: the turn did not go on after the power" % rank
	await _seconds(CardTable.SHOW_SEC)
	_card_table.pace = pace
	return ""


## Test helper: everything that lies on the table as rectangles seen from above:
## {"name", "group", "at" (x, z), "along" (unit, the direction of the second half-size), "half"}.
func _table_things() -> Array[Dictionary]:
	var things: Array[Dictionary] = []
	var local: Vector3 = _card_table._local_dir
	var mine: Vector2 = Vector2(local.x, local.z)
	for seat: int in range(_card_table._cards.size()):
		var dir: Vector3 = _card_table._seats[seat]["dir"]
		for slot: int in range((_card_table._cards[seat] as Array).size()):
			var at: Vector3 = _card_table._slot_pos(seat, slot)
			things.append({"name": "card %d of seat %d" % [slot, seat], "group": "row %d" % seat, "at": Vector2(at.x, at.z),
					"along": Vector2(dir.x, dir.z), "half": CardArt.CARD_SIZE * 0.5})
	var flat: Array[Array] = [
		["deck", _card_table._pile_pos(true), CardArt.CARD_SIZE * 0.5],
		["discard pile", _card_table._pile_pos(false), CardArt.CARD_SIZE * 0.5],
		["bell", _card_table._bell.global_position, Vector2(0.040, 0.040)],
		["score pad", _card_table._pad.global_position, CardTable.PAD_SIZE * 0.5],
		["rules sheet", _card_table._sheet.global_position, CardTable.SHEET_SIZE * 0.5],
	]
	for thing: Array in flat:
		var at: Vector3 = thing[1]
		things.append({"name": thing[0], "group": thing[0], "at": Vector2(at.x, at.z), "along": mine, "half": thing[2]})
	var parked: Dictionary = _parked_box()
	if not parked.is_empty():
		things.append(parked)
	var pencil: Node3D = _card_table._pencil
	if pencil != null and pencil.visible:
		var tip_dir: Vector3 = -pencil.global_basis.z
		things.append({"name": "pencil", "group": "pencil", "at": Vector2(pencil.global_position.x, pencil.global_position.z),
				"along": Vector2(tip_dir.x, tip_dir.z).normalized(), "half": Vector2(CardTable.PENCIL_RADIUS, CardTable.PENCIL_HALF)})
	return things


func _rect_reach(rect: Dictionary, axis: Vector2) -> float:
	var along: Vector2 = rect["along"]
	var half: Vector2 = rect["half"]
	return half.x * absf(along.orthogonal().dot(axis)) + half.y * absf(along.dot(axis))


## Test helper: what is wrong with the card that `seat` holds. Everybody holds it in the hand. A
## friend's card from the deck shows no face. The local card is whole in the view and off the score pad.
func _held_card_problems(seat: int) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var held: MeshInstance3D = _card_table._held
	var hold: CharacterCardHold = _card_table._hand(seat)
	if held == null or hold == null or hold.card != held or hold.weight < 0.99 or hold.attach < 0.99:
		problems.append("seat %d does not hold its card in the hand" % seat)
		return problems
	if seat != _card_table.local_seat:
		if _card_table.rules.step == CardGameRules.Step.HOLD_DECK and held.mesh != CardArt.card_mesh(CardArt.BLANK):
			problems.append("the card a friend drew from the deck carries its face")
		return problems
	var camera: Camera3D = _player.active_camera()
	var screen: Rect2 = Rect2(Vector2.ZERO, Vector2(TEST_SIZE))
	var card_quad: PackedVector2Array = _screen_quad(camera, held.global_transform, CardArt.CARD_SIZE * 0.5)
	for corner: Vector2 in card_quad:
		if not screen.has_point(corner):
			problems.append("the card in the hand is not whole in the table view (corner at %s)" % corner)
			break
	# The pad with a margin of 1 cm around it.
	var pad_quad: PackedVector2Array = _screen_quad(camera, _card_table._pad.global_transform, CardTable.PAD_SIZE * 0.5 + Vector2(0.01, 0.01))
	if not Geometry2D.intersect_polygons(card_quad, pad_quad).is_empty():
		problems.append("the card in the hand covers the score pad")
	return problems


## Test helper: the corners on the screen of a flat thing with half-size `half` along its own X and Z.
func _screen_quad(camera: Camera3D, xform: Transform3D, half: Vector2) -> PackedVector2Array:
	var quad: PackedVector2Array = PackedVector2Array()
	for corner: Vector2 in [Vector2(-1.0, -1.0), Vector2(1.0, -1.0), Vector2(1.0, 1.0), Vector2(-1.0, 1.0)]:
		quad.append(camera.unproject_position(xform * Vector3(corner.x * half.x, 0.0, corner.y * half.y)))
	return quad


## Test helper: what overlaps on the table or hangs over its edge. Cards of one row may overlap.
func _table_layout_problems(tag: String) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var things: Array[Dictionary] = _table_things()
	var center: Vector3 = _room.table_center()
	var radius: float = float((_room.data.get("table", {}) as Dictionary).get("radius", 0.75))
	for index: int in range(things.size()):
		var a: Dictionary = things[index]
		var along: Vector2 = a["along"]
		var half: Vector2 = a["half"]
		var offset: Vector2 = (a["at"] as Vector2) - Vector2(center.x, center.z)
		var far: float = 0.0
		for corner: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
			far = maxf(far, (offset + along.orthogonal() * half.x * corner.x + along * half.y * corner.y).length())
		if far > radius:
			problems.append("%s: %s hangs over the table edge (%.3f m from the centre)" % [tag, a["name"], far])
		for later: int in range(index + 1, things.size()):
			var b: Dictionary = things[later]
			if String(a["group"]) == String(b["group"]):
				continue
			var between: Vector2 = (b["at"] as Vector2) - (a["at"] as Vector2)
			var apart: bool = false
			for axis: Vector2 in [along, along.orthogonal(), b["along"], (b["along"] as Vector2).orthogonal()]:
				if absf(between.dot(axis)) > _rect_reach(a, axis) + _rect_reach(b, axis) - 0.001:
					apart = true
			if not apart:
				problems.append("%s: %s and %s overlap" % [tag, a["name"], b["name"]])
	return problems


## Test helper: turns the wheel `steps` notches (in or out) with the pointer over the world point
## `point` and lets the view arrive. Returns how far the point then is from the screen place the
## zoom promises for it, in pixels.
func _test_zoom(point: Vector3, steps: int) -> float:
	var camera: Camera3D = _player.active_camera()
	var pixel: Vector2 = camera.unproject_position(point)
	for step: int in range(absi(steps)):
		_zoom_at(pixel, signi(steps))
	_update_zoom(-1.0)
	await _frames(2)
	var middle: Vector2 = Vector2(TEST_SIZE) * 0.5
	var promised: Vector2 = middle + (pixel - middle) * (1.0 - CardTable.ZOOM_CENTER * _zoom_goal)
	return snappedf(camera.unproject_position(point).distance_to(promised), 0.1)


## Test helper: how wide the first card of a seat's row is on the screen, in pixels.
func _test_card_px(seat: int) -> float:
	var camera: Camera3D = _player.active_camera()
	var middle: Vector3 = _card_table._slot_pos(seat, 0)
	var half: Vector3 = Vector3.UP.cross(_card_table._seats[seat]["dir"] as Vector3) * (CardArt.CARD_SIZE.x * 0.5)
	return snappedf(camera.unproject_position(middle + half).distance_to(camera.unproject_position(middle - half)), 0.1)


## Test helper: the same moment of the game at rest and zoomed in on the own row, on the row of the
## friend across the table and on that friend's face (`c_<tag>_zoom_<what>.png`). Returns card
## widths on the screen and how well the zoom kept the pointer's place.
func _shoot_zoom(tag: String, problems: PackedStringArray) -> Dictionary:
	var out: Dictionary = {}
	var me: int = _card_table.local_seat
	var across: int = me
	for seat: int in range(_card_table._seats.size()):
		if (_card_table._seats[seat]["dir"] as Vector3).dot(_focus_dir) < (_card_table._seats[across]["dir"] as Vector3).dot(_focus_dir):
			across = seat
	var rest: Transform3D = _player.active_camera().global_transform
	out["rest_own_px"] = _test_card_px(me)
	out["rest_across_px"] = _test_card_px(across)
	await _shot("c_%s_zoom_rest" % tag)
	var looks: Array[Array] = [
		["own", _card_table._slot_pos(me, 0), 4, me],
		["across", _card_table._slot_pos(across, 0), 4, across],
		["face", _card_table._seats[across]["eye"], 2, across],
	]
	for look: Array in looks:
		var what: String = look[0]
		out["%s_drift_px" % what] = await _test_zoom(look[1], int(look[2]))
		out["%s_px" % what] = _test_card_px(int(look[3]))
		out["%s_fov" % what] = snappedf(_player.active_camera().fov, 0.1)
		await _shot("c_%s_zoom_%s" % [tag, what])
		await _test_zoom(look[1], -4)
		var back: Transform3D = _player.active_camera().global_transform
		if not back.is_equal_approx(rest) or not is_equal_approx(_player.active_camera().fov, CardTable.FOCUS_FOV):
			problems.append("zooming out after '%s' did not lead back to the view at rest" % what)
	if float(out["own_drift_px"]) > 3.0 or float(out["across_drift_px"]) > 3.0:
		problems.append("the zoom did not keep the card where it promised (%s)" % [out])
	if float(out["across_px"]) < 90.0:
		problems.append("a card across the table is too small to read when zoomed in (%.1f px)" % float(out["across_px"]))
	return out


## Every card shown on the table matches the rules: rows as long as the rules' rows, a face-up card
## shows its face to everybody, a face-down card shows none.
func _table_matches_rules(rules: CardGameRules) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var blank: Mesh = CardArt.card_mesh(CardArt.BLANK)
	for seat: int in range(rules.seat_count):
		var row: Array = _card_table._cards[seat]
		if row.size() != rules.row_size(seat):
			problems.append("seat %d shows %d cards, the rules have %d" % [seat, row.size(), rules.row_size(seat)])
			continue
		for slot: int in range(row.size()):
			var shown: MeshInstance3D = row[slot]
			var wanted: Mesh = CardArt.card_mesh(rules._slots[seat][slot]) if rules.is_revealed(seat, slot) else blank
			if shown == null or shown.mesh != wanted:
				problems.append("seat %d card %d shows the wrong face (face up: %s)" % [seat, slot, rules.is_revealed(seat, slot)])
	problems.append_array(_stray_cards())
	return problems


## Test helper: cards of the rows that do not lie at their places (call it when nothing is moving).
func _stray_cards() -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	for seat: int in range(_card_table._cards.size()):
		var row: Array = _card_table._cards[seat]
		for slot: int in range(row.size()):
			var card: MeshInstance3D = row[slot]
			if card == null:
				continue
			var place: Transform3D = _card_table._row_xform(seat, slot)
			var off: float = card.global_position.distance_to(place.origin)
			var tilt: float = rad_to_deg(card.global_basis.y.angle_to(place.basis.y))
			if off > 0.003 or tilt > 2.0:
				problems.append("seat %d card %d does not lie at its place (%.0f mm off, tilted %.0f degrees)" % [seat, slot, off * 1000.0, tilt])
	return problems


## Plays a whole card game from the local seat: everything by hand through the table's targets,
## decisions by the same brain the friends use. Returns {problems, ...numbers for the report}.
func _play_cards() -> Dictionary:
	var problems: PackedStringArray = PackedStringArray()
	var out: Dictionary = {"problems": problems}
	await _hover_shot(_card_table.target_of_kind("box"), "h_hover_lid")
	# The lid: a short pull lets it stick and slide back, a long one pulls it off and opens the game.
	if await _pull_lid(6, 0.25, false) < 0:
		problems.append("the lid could not be taken hold of")
		return out
	out["lid_short_pull_lift_mm"] = snappedf(_card_table.lid_lift() * 1000.0, 0.1)
	await _shot("e_lid_stuck", true)
	_card_table.drag_end()
	await _seconds(0.4)
	if _card_table.is_open() or not _state.table_game_prop.is_empty():
		problems.append("a short pull on the lid opened the game")
		return out
	if absf(_card_table.lid_lift()) > 0.0005:
		problems.append("the lid did not go back (%.1f mm above the box)" % (_card_table.lid_lift() * 1000.0))
	var steps: int = await _pull_lid(20, 1.0, true)
	if not _card_table.is_open() or _card_rules == null:
		_card_table.drag_end()
		problems.append("the lid could not be pulled off")
		return out
	out["lid_steps_to_open"] = steps
	await _seconds(0.5)
	await _shot("e_lid_off", true)
	# The whole game lies in the open box (play test v03).
	problems.append_array(_pieces_in_box_problems())
	var box_middle: Vector3 = _card_table._box_look.global_position
	await _test_zoom(box_middle, 4)
	await _shot("b_box_open_with_game")
	await _test_zoom(box_middle, -4)
	# "Vyndat hru": the pieces leave the box one after another, then the open box is parked.
	var lift: Dictionary = _card_table.target_of_kind("box")
	if String(lift.get("act", "")) != "lift" or not _table_use(lift):
		problems.append("the game could not be taken out of the box")
	var clips: PackedStringArray = PackedStringArray()
	var out_of_box: Dictionary = {}
	var unpack_wait: float = 0.0
	var unpack_shots: PackedStringArray = PackedStringArray(["b_unpacking", "b_unpacking_deck"])
	while (_card_table._deck_lifting() or _card_table._flying(_card_table._box)) and unpack_wait < 6.0:
		await get_tree().process_frame
		unpack_wait += get_process_delta_time()
		_box_clips(out_of_box, clips, false)
		if unpack_shots.size() == 2 and unpack_wait > 0.95 or unpack_shots.size() == 1 and unpack_wait > 1.5:
			await _shot(unpack_shots[0])
			unpack_shots.remove_at(0)
	out["unpack_s"] = snappedf(unpack_wait, 0.1)
	var rules: CardGameRules = _card_rules
	var me: int = _card_table.local_seat
	# The friends' lines during the first match (G3 slice A).
	var talk_seen: Dictionary = {"lines": 0, "speakers": {}, "situations": {}, "counting": true}
	if _talk == null:
		problems.append("the friends do not talk at the table (no TableTalk while the game is out)")
	else:
		_talk.spoke.connect(func(seat: int, _text: String, _face: int) -> void:
			if not bool(talk_seen["counting"]):
				return
			var situation: String = String(_talk.current().get("situation", ""))
			var by_situation: Dictionary = talk_seen["situations"]
			by_situation[situation] = int(by_situation.get(situation, 0)) + 1
			if not situation.begins_with("react_"):
				talk_seen["lines"] = int(talk_seen["lines"]) + 1
				(talk_seen["speakers"] as Dictionary)[seat] = true)
	var brain: CardGameAI = CardGameAI.new(me, rules.seat_count, 99, {"call_at": 9, "max_unknown": 1, "patience": 2}, rules.config)
	rules.happened.connect(brain.observe)
	rules.secret.connect(func(to: int, event: Dictionary) -> void:
		if to == me:
			brain.learn(event))
	var sets: Dictionary[String, int] = {"local_matched": 0, "local_failed": 0, "local_penalty": 0, "any": 0, "deck_out": 0, "calls": 0}      # lambdas copy plain locals
	# The master bus keeps the first second after the first call: the bell must be in the mix.
	var capture: AudioEffectCapture = AudioEffectCapture.new()
	capture.buffer_length = 1.0          # before it goes on the bus, which makes the buffer
	AudioServer.add_bus_effect(0, capture)
	rules.happened.connect(func(event: Dictionary) -> void:
		var kind: String = String(event["type"])
		if kind == "call":
			sets["calls"] += 1
			if sets["calls"] == 1:
				capture.clear_buffer()      # a full buffer takes no more frames, so this keeps the second after the call
		if kind == "reveal_start" and bool(event.get("deck_out", false)):
			sets["deck_out"] += 1
		if kind == "set_matched" or kind == "set_failed":
			sets["any"] += 1
			if int(event["seat"]) == me:
				sets["local_matched" if kind == "set_matched" else "local_failed"] += 1
				if bool(event.get("penalty", false)):
					sets["local_penalty"] += 1)
	var rigged: int = -1
	var power_tests: int = 0
	await _seconds(0.2)
	await _shot("17_game_laid_out", true)
	if _card_table._deck_travel < 1.0 or not _card_table._bell.visible:
		problems.append("the deck did not come out of the box")
	problems.append_array(_pieces_home_problems())
	await _hover_shot(_card_table.target_of_kind("box"), "h_hover_parked_box")
	await _hover_shot(_card_table.target_of_kind("deck"), "h_hover_deck")
	var parked: Dictionary = _parked_box()
	if not parked.is_empty():
		var reach: float = 0.0
		for corner: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
			var at: Vector2 = (parked["at"] as Vector2) + (parked["along"] as Vector2).orthogonal() * (parked["half"] as Vector2).x * corner.x \
					+ (parked["along"] as Vector2) * (parked["half"] as Vector2).y * corner.y
			reach = maxf(reach, at.distance_to(Vector2(_room.table_center().x, _room.table_center().z)))
		out["box_park_reach_m"] = snappedf(reach, 0.001)
		if reach > 0.74:
			problems.append("the parked box reaches %.3f m from the table centre (at most 0.74)" % reach)

	# The rules: a folded leaflet; a click takes it up before the eyes and opens it, it is read from
	# the paper itself, and a click folds it and puts it back (play test v03).
	var leaflet_home: Vector3 = _card_table._sheet.global_position
	await _test_zoom(leaflet_home, 4)
	await _shot("p_rules_folded")
	await _test_zoom(leaflet_home, -4)
	await _test_zoom(_card_table._pad.global_position, 4)
	await _shot("p_pad_close")
	await _test_zoom(_card_table._pad.global_position, -4)
	if not _table_use(_card_table.target_of_kind("sheet")):
		problems.append("the rules could not be taken up")
	await _seconds(CardTable.READ_LIFT_SEC + CardTable.READ_OPEN_SEC * 0.4)
	var opening: Tween = _card_table._sheet.get_meta(&"tween")      # held while the picture is taken
	opening.pause()
	await _shot("p_rules_opening")
	opening.play()
	await _seconds(CardTable.READ_OPEN_SEC * 0.6 + 0.3)
	problems.append_array(_rules_reading_problems(out))
	await _shot("p_rules_sheet", true)
	_focus_click(MOUSE_BUTTON_LEFT)
	await _seconds(CardTable.READ_OPEN_SEC + CardTable.READ_LIFT_SEC + 0.3)
	if _card_table.rules_shown() or _card_table._sheet.global_position.distance_to(leaflet_home) > 0.002:
		problems.append("the rules did not go back to their place on the table")

	# Shuffle and deal, one card per click.
	if not _table_do({"cmd": "shuffle"}):
		problems.append("the deck could not be shuffled")
	await _seconds(1.0)
	var dealt: int = 0
	while rules.phase == CardGameRules.Phase.DEAL and dealt < 40:
		if not _table_do({"cmd": "deal"}):
			break
		dealt += 1
		await _seconds(0.09)
	await _seconds(0.5)
	if dealt != rules.seat_count * rules.cards_per_seat() or rules.phase != CardGameRules.Phase.PEEK:
		problems.append("dealing ended after %d cards in phase %d" % [dealt, rules.phase])
	for row: Array in _card_table._cards:
		for card: Variant in row:
			if card == null:
				problems.append("a dealt card has no card on the table")
	out["card_deck_after_deal"] = rules.deck_count()
	if rules.discard_count() != 1 or not _card_table._discard_top.visible \
			or _card_table._discard_top.mesh != CardArt.card_mesh(rules.discard_top()):
		problems.append("after the deal the discard pile does not show its first card")
	var own_card: Dictionary = _card_table.target_for({"cmd": "peek", "slot": 0})
	if not own_card.is_empty():
		var camera: Camera3D = _player.active_camera()
		var pixel: Vector2 = camera.unproject_position(_aim_of(own_card))
		_card_table.hover_ray(camera.project_ray_origin(pixel), camera.project_ray_normal(pixel))
	await _shot("18_cards_dealt", true)
	_card_table.clear_hover()
	problems.append_array(_table_layout_problems("four cards each"))
	# Play goes clockwise seen from above (A1 F10): the seat after the local one sits on the local
	# player's left, the seat before on the right, both by the seats' places and on the screen.
	var next_seat: Dictionary = _card_table._seats[(me + 1) % rules.seat_count]
	var last_seat: Dictionary = _card_table._seats[(me + rules.seat_count - 1) % rules.seat_count]
	var left: Vector3 = Vector3.UP.cross(-(_card_table._seats[me]["dir"] as Vector3))
	var order_camera: Camera3D = _player.active_camera()
	var next_x: float = order_camera.unproject_position(next_seat["eye"]).x
	var last_x: float = order_camera.unproject_position(last_seat["eye"]).x
	var middle_x: float = order_camera.get_viewport().get_visible_rect().size.x * 0.5
	out["card_next_seat_left"] = snappedf((next_seat["dir"] as Vector3).dot(left), 0.01)
	if (next_seat["dir"] as Vector3).dot(left) < 0.1 or (last_seat["dir"] as Vector3).dot(left) > -0.1 \
			or next_x > middle_x or last_x < middle_x:
		problems.append("play does not go clockwise: next seat %.2f to the left, at x %.0f; last seat %.2f, at x %.0f" \
				% [(next_seat["dir"] as Vector3).dot(left), next_x, (last_seat["dir"] as Vector3).dot(left), last_x])

	# The two looks at own cards, one right after the other: each card shows the face the rules told
	# this seat and nobody else's, and the two stand side by side before the eyes.
	var looked: Array[int] = []
	for count: int in range(2):
		var look: Dictionary = brain.next_command(rules.view_for(me))
		if String(look.get("cmd", "")) != "peek" or not _table_do(look):
			problems.append("look %d at an own card failed (%s)" % [count + 1, rules.last_error])
			break
		looked.append(int(look["slot"]))
		await _seconds(0.6)
	if looked.size() == 2:
		var view_camera: Camera3D = _player.active_camera()
		var quads: Array[PackedVector2Array] = []
		for slot: int in looked:
			var up: MeshInstance3D = _card_table._cards[me][slot]
			if up.mesh != CardArt.card_mesh(rules._slots[me][slot]):
				problems.append("the card looked at does not show its own face (card %d)" % slot)
			if up.global_position.y < _card_table._center.y + 0.08:
				problems.append("the card looked at is not lifted before the eyes (card %d)" % slot)
			var quad: PackedVector2Array = _screen_quad(view_camera, up.global_transform, CardArt.CARD_SIZE * 0.5)
			for corner: Vector2 in quad:
				if not Rect2(Vector2.ZERO, Vector2(TEST_SIZE)).has_point(corner):
					problems.append("the card looked at is not whole in the view (card %d, corner at %s)" % [slot, corner])
					break
			quads.append(quad)
		if not Geometry2D.intersect_polygons(quads[0], quads[1]).is_empty():
			problems.append("two cards looked at one after the other cover each other")
		out["card_two_looks"] = looked
		await _shot("19_looking_at_own_card", true)
		var face_blank: Mesh = CardArt.card_mesh(CardArt.BLANK)
		for seat: int in range(rules.seat_count):
			for slot: int in range(rules.cards_per_seat()):
				if (seat != me or not looked.has(slot)) and (_card_table._cards[seat][slot] as MeshInstance3D).mesh != face_blank:
					problems.append("a face-down card carries a face (seat %d, card %d)" % [seat, slot])

	# The rest of the game. Two moments are shown at the normal pace, then the table plays fast.
	var shots: Dictionary[String, bool] = {}
	var turns: int = 0
	var deadline: int = Time.get_ticks_msec() + 240000
	while rules.phase != CardGameRules.Phase.GAME_OVER and Time.get_ticks_msec() < deadline and problems.is_empty():
		match rules.phase:
			CardGameRules.Phase.BOXED:
				_table_do({"cmd": "shuffle"})
			CardGameRules.Phase.DEAL:
				_table_do({"cmd": "deal"})
			CardGameRules.Phase.SCORE:
				if not shots.has("revealed"):
					shots["revealed"] = true
					await _seconds(0.6)
					await _shot("22_round_revealed", true)
					out["zoom"] = await _shoot_zoom("revealed", problems)
				turns += rules.turns_taken()
				if not _table_do({"cmd": "write_score"}):
					problems.append("the score could not be written")
				if not shots.has("score"):
					shots["score"] = true
					problems.append_array(await _check_pencil(out))
					await _seconds(0.5)
					await _shot("23_score_written", true)
			CardGameRules.Phase.ROUND_DONE:
				_table_do({"cmd": "collect"})
			_:
				# First of all the three kinds of power, once each, played through the click targets.
				# (Before the pair is rigged: the swap power would carry one card of the pair away.)
				if power_tests < POWER_TEST_RANKS.size() and rules.phase == CardGameRules.Phase.PLAY and rules.current_seat == me \
						and rules.step == CardGameRules.Step.CHOOSE and rules.deck_count() > 6:
					_set_friends_calling(false)      # until the local row has grown to LONG_ROW cards
					var failed: String = await _test_power(rules, me, POWER_TEST_RANKS[power_tests])
					power_tests += 1
					if not failed.is_empty():
						problems.append(failed)
					out["card_power_tests"] = power_tests
					continue
				if rigged == -1 and power_tests == POWER_TEST_RANKS.size() and rules.phase == CardGameRules.Phase.PLAY \
						and rules.current_seat == me and rules.step == CardGameRules.Step.CHOOSE and rules.discard_count() > 0:
					rigged = _rig_pair(rules, brain, me)
					out["card_rigged_rank"] = rigged
					_set_friends_calling(false)
				var command: Dictionary = brain.next_command(rules.view_for(me))
				if not command.is_empty():
					var cmd: String = String(command["cmd"])
					if cmd == "power_swap":
						for target: Dictionary in _card_table.targets():
							if String(target.get("act", "")) == "select" and int(target["slot"]) == int(command["slot"]):
								_table_use(target)
					# After the first set, the local seat names unequal cards on purpose until its row is
					# LONG_ROW cards long: the failed set goes through the same targets and grows the row.
					# Three wrong cards while the deck has a card left: a penalty card comes too.
					var forced: bool = false
					var grows: int = 1
					if sets["local_matched"] > 0 and not shots.has("long") and cmd in ["swap", "swap_many", "discard"] \
							and rules.row_size(me) < LONG_ROW:
						var with_penalty: bool = rules.row_size(me) + 2 <= LONG_ROW and rules.deck_count() > 0
						var unequal: Array = _unequal_set(rules, me, 3 if with_penalty else 2)
						if unequal.is_empty() and with_penalty:
							with_penalty = false
							unequal = _unequal_set(rules, me, 2)
						if not unequal.is_empty():
							command = {"cmd": "swap_many", "slots": unequal}
							cmd = "swap_many"
							forced = true
							grows = 2 if with_penalty else 1
					var long_now: bool = forced and rules.row_size(me) + grows == LONG_ROW
					var penalty_now: bool = forced and grows == 2 and not long_now and not shots.has("penalty")
					if long_now or penalty_now:
						_card_table.pace = 1.0
					var first_set: bool = cmd == "swap_many" and sets["local_matched"] + sets["local_failed"] == 0
					if cmd == "swap_many":
						# Right click on every card of the set, then a left click on one of them confirms.
						if first_set:
							_card_table.pace = 1.0
						for slot_value: Variant in command["slots"]:
							if not _table_mark(_markable(me, int(slot_value))):
								problems.append("own card %d could not be marked" % int(slot_value))
						# The marked card the player clicks to confirm takes the new card (rule sheet: the
						# new card goes in place of one of the given-away cards, the player's choice).
						for slot_value: Variant in command["slots"]:
							var confirm: Dictionary = _markable(me, int(slot_value))
							var named: Array = (confirm.get("cmd", {}) as Dictionary).get("slots", [])
							if named.is_empty() or int(named[0]) != int(slot_value):
								problems.append("a click on marked own card %d puts the new card on card %s" \
										% [int(slot_value), str(named[0]) if not named.is_empty() else "none"])
						if _card_table._mark_line.shown_nodes().size() != (command["slots"] as Array).size():
							problems.append("%d cards are marked but %d are outlined" \
									% [(command["slots"] as Array).size(), _card_table._mark_line.shown_nodes().size()])
						if first_set:
							await _seconds(0.3)
							await _shot("25_cards_marked", true)
							await _hover_shot(_markable(me, int((command["slots"] as Array)[0])), "h_marks_and_hover")
							problems.append_array(await _marked_under_pointer(me, command["slots"], out))
					var done: bool = _card_table.secondary() if cmd == "skip_power" else _table_do(command)
					if not done:
						problems.append("the local seat could not play %s (%s)" % [JSON.stringify(command), rules.last_error])
					elif first_set:
						await _seconds(0.55)
						await _shot("26_set_turned_over", true)
						# Settled (wait + flight) but before the next friend may move (`_busy` after a set is longer).
						await _seconds(CardTable.SHOW_SEC * 0.7 + CardTable.MOVE_SEC + 0.12 - 0.55)
						problems.append_array(_table_matches_rules(rules))
						out["card_row_after_set"] = rules.row_size(me)
						await _shot("27_row_after_set", true)
						_card_table.pace = 8.0
					elif penalty_now:
						shots["penalty"] = true
						var row_before: int = rules.row_size(me) - 2
						await _seconds(CardTable.SHOW_SEC * 0.7 + CardTable.MOVE_SEC + 0.12)
						problems.append_array(_table_matches_rules(rules))
						var face_up: int = 0
						for slot: int in range(rules.row_size(me)):
							face_up += 1 if rules.is_revealed(me, slot) else 0
						if sets["local_penalty"] != 1 or face_up < 3 or rules.is_revealed(me, rules.row_size(me) - 1):
							problems.append("three wrong cards: no penalty card, or the wrong cards do not lie face up (row %d -> %d, face up %d)" \
									% [row_before, rules.row_size(me), face_up])
						await _shot("p_penalty_card", true)
						_card_table.pace = 8.0
					elif long_now:
						shots["long"] = true
						await _seconds(CardTable.SHOW_SEC * 0.7 + CardTable.MOVE_SEC + 0.12)
						problems.append_array(_table_matches_rules(rules))
						out["card_long_row"] = rules.row_size(me)
						await _shot("28_long_row", true)
						problems.append_array(_table_layout_problems("long row"))
						_set_friends_calling(true)
						_card_table.pace = 8.0
					elif cmd == "draw" and not shots.has("holding"):
						shots["holding"] = true
						await _seconds(0.7)
						await _shot("20_holding_drawn_card", true)
						problems.append_array(_held_card_problems(me))
						problems.append_array(_stray_cards())
						# A closer look at the card in the hand.
						var in_hand: Vector3 = _card_table._held.global_position
						await _test_zoom(in_hand, 2)
						await _shot("d_holding_zoom_hand")
						await _test_zoom(in_hand, -2)
				elif rules.phase == CardGameRules.Phase.PLAY and rules.current_seat != me and shots.has("holding") and not shots.has("friend"):
					shots["friend"] = true
					# At the normal pace, until a friend has a card in the hand (a friend may also ring at once).
					_card_table.pace = 1.0
					var waited: float = 0.0
					while waited < 8.0 and rules.current_seat != me and rules.phase == CardGameRules.Phase.PLAY:
						var friend_hold: CharacterCardHold = _card_table._hand(rules.current_seat)
						if _card_table._held != null and friend_hold != null and friend_hold.card == _card_table._held and friend_hold.weight >= 0.99:
							problems.append_array(_held_card_problems(rules.current_seat))
							out["card_friend_hold_checked"] = true
							break
						await _seconds(0.05)
						waited += 0.05
					await _shot("21_friend_plays", true)
					if rules.phase == CardGameRules.Phase.PLAY and rules.current_seat != me:
						problems.append_array(await _test_talk_reaction(out))
					_card_table.pace = 8.0
		await _seconds(0.04)
	if rules.phase != CardGameRules.Phase.GAME_OVER:
		if problems.is_empty():
			problems.append("the card game did not finish (phase %d, round %d)" % [rules.phase, rules.round_number])
		return out
	_card_table.pace = 1.0
	await _seconds(0.8)
	await _shot("24_game_over", true)
	out["card_rounds"] = rules.history.size()
	out["card_turns"] = turns
	out["card_totals"] = rules.totals.duplicate()
	out["card_winners"] = rules.winners.duplicate()
	out["card_sets_local"] = [sets["local_matched"], sets["local_failed"]]
	out["card_sets_all"] = sets["any"]
	out["card_penalties_local"] = sets["local_penalty"]
	out["card_deck_out_rounds"] = sets["deck_out"]
	talk_seen["counting"] = false
	out["talk_lines"] = talk_seen["lines"]
	out["talk_speakers"] = (talk_seen["speakers"] as Dictionary).size()
	out["talk_situations"] = talk_seen["situations"]
	if int(talk_seen["lines"]) < 3 or (talk_seen["speakers"] as Dictionary).size() < 2:
		problems.append("in the first match the friends said %d lines from %d friends (at least 3 from 2)" \
				% [int(talk_seen["lines"]), (talk_seen["speakers"] as Dictionary).size()])
	if not (talk_seen["situations"] as Dictionary).has("react_praise"):
		problems.append("the quick reaction got no answer during the match")
	problems.append_array(await _test_talk_moods(out))
	if sets["local_penalty"] == 0:
		problems.append("the local seat never got a penalty card for three wrong cards")
	if sets["local_matched"] == 0:
		problems.append("the local seat never swapped several equal cards at once (rig rank %d)" % rigged)
	if not shots.has("long"):
		problems.append("the local row never grew to %d cards" % LONG_ROW)
	if _card_table.npc_refusals > 0:
		problems.append("%d commands of the friends were refused by the rules" % _card_table.npc_refusals)
	if _pick_misses > 0:
		problems.append("%d things on the table were not found by a view ray through them" % _pick_misses)
	out["outline_checks"] = _outline_checks
	if _outline_misses > 0:
		problems.append("%d times the hover outline was not on the thing under the pointer" % _outline_misses)

	# A second game of one round: the hand of two 12s and two 13s, and a total of exactly 100.
	if not _table_do({"cmd": "collect"}):
		problems.append("the cards could not be collected")
	await _seconds(0.8)
	if problems.is_empty():
		problems.append_array(await _play_storm_round(rules, me, out))

	# A third round: the local row grows to VERY_LONG_ROW cards and every card must still be clickable.
	if not _table_do({"cmd": "collect"}):
		problems.append("the cards could not be collected")
	await _seconds(0.8)
	if problems.is_empty():
		problems.append_array(await _play_long_row_round(rules, me, out))

	# Collect the cards and put the game back into its box.
	if not _table_do({"cmd": "collect"}):
		problems.append("the cards could not be collected")
	await _seconds(0.8)
	var box: Dictionary = _card_table.target_of_kind("box")
	if String(box.get("act", "")) != "pack" or not _table_use(box) or _card_table.is_open() or not _state.table_game_prop.is_empty():
		problems.append("the game could not be packed away")
	# "Sklidit hru": the pieces go back into the box one after another, then the lid goes on.
	var pack_wait: float = 0.0
	var pack_shot: bool = false
	var into_box: Dictionary = {}
	while _card_table.packing() and pack_wait < 5.0:
		await get_tree().process_frame
		pack_wait += get_process_delta_time()
		_box_clips(into_box, clips, true)
		if not pack_shot and pack_wait > 0.7:
			pack_shot = true
			await _shot("b_packing")
	out["pack_s"] = snappedf(pack_wait, 0.1)
	out["box_clips"] = clips.size()
	if not clips.is_empty():
		problems.append("pieces went through the box: %s" % "; ".join(clips.slice(0, 4)))
	if _card_table.packing():
		problems.append("packing the game did not end")
	for piece: Node3D in [_card_table._deck_stack, _card_table._deck_top, _card_table._discard_top, _card_table._bell,
			_card_table._pad, _card_table._pencil, _card_table._sheet]:
		if piece.visible:
			problems.append("after packing %s is still out" % piece.name)
	await _seconds(0.3)
	await _shot("e_box_packed", true)
	var packed_box: CardBox = _card_table._box_look
	if packed_box != null and (not packed_box.lid.transform.is_equal_approx(packed_box.lid_closed()) or packed_box.global_basis.z.dot(Vector3.UP) < 0.95):
		problems.append("after packing the box is not closed and lying cover up")
	if _card_table._box.freeze:
		problems.append("after packing the box stays frozen: it could not be carried away")
	problems.append_array(_sound_problems(sets["calls"], capture, out))
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	return out


## Test (G3 slice A): while a friend plays, the reaction keys are shown; the real key 3 ("Pochválit") lifts
## that friend's spirits by its character, the friend answers at once with a smile, the subtitle shows the
## answer with the friend's name and nothing else, and a second reaction waits for the cooldown.
func _test_talk_reaction(out: Dictionary) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	if _talk == null:
		return problems
	await get_tree().process_frame
	var target: int = _talk.reaction_target()
	if target < 0 or not _talk.can_react():
		problems.append("while a friend plays no quick reaction is possible (target %d)" % target)
		return problems
	if not _reactions.visible or (_reactions.get_child(0) as Label).text != _talk_names[target]:
		problems.append("the reaction keys are not shown with the friend's name while it plays")
	await _shot("c_talk_reaction_keys", true)
	target = _talk.reaction_target()              # taking the picture takes a while, the turn may have passed on
	if target < 0 or not _talk.can_react():
		problems.append("after the picture no quick reaction is possible (target %d)" % target)
		return problems
	var before: float = _talk.mood(target).nalada
	var lift: float = float(TableTalk.REACTIONS[&"praise"]["nalada"][_talk.character(target)])
	_probe_input = true
	var press: InputEventKey = InputEventKey.new()
	press.physical_keycode = KEY_3
	press.keycode = KEY_3
	press.pressed = true
	Input.parse_input_event(press)
	await get_tree().process_frame
	await get_tree().process_frame
	var release: InputEventKey = press.duplicate()
	release.pressed = false
	Input.parse_input_event(release)
	await get_tree().process_frame
	_probe_input = false
	var line: Dictionary = _talk.current()
	out["talk_reaction"] = {"seat": target, "character": _talk.character(target), "nalada_before": snappedf(before, 0.01),
			"nalada_after": snappedf(_talk.mood(target).nalada, 0.01), "answer": String(line.get("text", ""))}
	if _talk.reactions_made != 1:
		problems.append("the key 3 made %d reactions (1 expected)" % _talk.reactions_made)
		return problems
	if absf(_talk.mood(target).nalada - minf(before + lift, FriendMood.LIMIT)) > 0.01:
		problems.append("praise moved the friend's spirits from %.2f to %.2f (%.2f expected)" % [before, _talk.mood(target).nalada, minf(before + lift, FriendMood.LIMIT)])
	if String(line.get("situation", "")) != "react_praise" or int(line.get("seat", -1)) != target:
		problems.append("the praised friend did not answer at once (%s)" % line)
	var rig: CharacterRig = _card_table._seats[target]["rig"]
	if rig == null or rig.get_expression() != CharacterRig.ExpressionState.SMILE:
		problems.append("the praised friend does not smile")
	if not _subtitle.visible or (_subtitle.get_child(0) as Label).text != "%s:" % _talk_names[target] \
			or (_subtitle.get_child(1) as Label).text != String(line.get("text", "")):
		problems.append("the subtitle does not show the answer: '%s %s'" % [(_subtitle.get_child(0) as Label).text, (_subtitle.get_child(1) as Label).text])
	if not _reactions_plate.visible or not is_equal_approx(_reactions_plate.modulate.a, REACTIONS_WAIT_ALPHA):
		problems.append("during the cooldown the reaction keys are not dimmed (shown %s, alpha %.2f)" % [_reactions_plate.visible, _reactions_plate.modulate.a])
	if _react(&"laugh"):
		problems.append("a second reaction was taken during the cooldown")
	await _shot("c_talk_answer", true)
	return problems


## Test (G3 slice A): a friend's face between events follows its mood (elated: smile, annoyed: frown), the
## friends' comfort follows the stove, and when it goes out (time driven by the test) each gets cold when
## its comfort has fallen to -1 at FriendMood.POHODA_PER_SEC, and somebody says so. Moods and the stove
## are put back afterwards.
func _test_talk_moods(out: Dictionary) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	if _talk == null:
		return problems
	# A friend without a passing face (winners smile for a while after the game).
	var seat: int = -1
	for _wait: int in range(100):
		for index: int in range(_talk.seat_count()):
			if _talk.is_friend(index) and not _card_table._moods.has(index):
				seat = index
				break
		if seat >= 0:
			break
		await _seconds(0.1)
	if seat < 0:
		problems.append("no friend's face came back to rest after the game")
		return problems
	var rig: CharacterRig = _card_table._seats[seat]["rig"]
	var saved: float = _talk.mood(seat).nalada
	var faces: Dictionary = {}
	for case: Array in [[FriendMood.LIMIT, CharacterRig.ExpressionState.SMILE, "nadseny"], [-FriendMood.LIMIT, CharacterRig.ExpressionState.SUSPICIOUS, "otraveny"],
			[0.0, CharacterRig.ExpressionState.NEUTRAL, "soustredeny"]]:
		_talk.mood(seat).nalada = float(case[0])
		await get_tree().process_frame
		await get_tree().process_frame
		faces[case[2]] = rig.get_expression()
		if rig.get_expression() != case[1]:
			problems.append("a %s friend shows face %d between events (%d expected)" % [case[2], rig.get_expression(), case[1]])
		if case[2] == "nadseny":
			await _shot("c_talk_face_elated")
	_talk.mood(seat).nalada = saved
	out["talk_resting_faces"] = faces
	# The stove goes out: comfort falls over minutes of the test's time.
	var fire_before: Dictionary = _state.stove.snapshot()
	var comfort: Array[float] = []
	for index: int in range(_talk.seat_count()):
		comfort.append(_talk.mood(index).pohoda if _talk.is_friend(index) else 0.0)
	_state.stove.make_cold()
	if _climate != null:
		_climate.settle(0.0)        # the test is about the friends' comfort, not about how slowly the room cools
	await get_tree().process_frame
	await get_tree().process_frame
	if _state.fire_level() > 0.0 or _talk.mood(seat).warmth > 0.0:
		problems.append("the friends feel warmth %.2f by a stove that went out" % _talk.mood(seat).warmth)
	# Each friend gets cold when its comfort has fallen from where it was to -1 at POHODA_PER_SEC: how long
	# that takes depends on how long the fire burned before. The test drives the time a second at a time.
	var said_before: int = _talk.lines_said
	var cold_at: Dictionary[int, int] = {}
	var expected_at: Dictionary[int, int] = {}
	var longest: int = 0
	for index: int in range(_talk.seat_count()):
		if _talk.is_friend(index):
			expected_at[index] = ceili((comfort[index] + FriendMood.TAG_AT) / FriendMood.POHODA_PER_SEC)
			longest = maxi(longest, expected_at[index])
	for second: int in range(1, longest + 31):
		_talk.tick(1.0)
		for index: int in expected_at:
			if not cold_at.has(index) and _talk.tag(index) == FriendMood.TAG_ZMRZLY:
				cold_at[index] = second
	var said_cold: bool = false
	var new_lines: int = mini(_talk.lines_said - said_before, _talk.history.size())
	for line: Dictionary in _talk.history.slice(_talk.history.size() - new_lines):
		said_cold = said_cold or String(line["situation"]) == "too_cold"
	out["talk_cold"] = {"pohoda_before": snappedf(comfort[seat], 0.01), "expected_s": expected_at, "cold_after_s": cold_at, "said_cold": said_cold}
	for index: int in expected_at:
		if not cold_at.has(index):
			problems.append("friend %d is not cold %d s after the stove went out (expected after %d s)" % [index, longest + 30, expected_at[index]])
		elif absi(cold_at[index] - expected_at[index]) > 3:
			problems.append("friend %d got cold %d s after the stove went out (expected after %d s)" % [index, cold_at[index], expected_at[index]])
	if not said_cold:
		problems.append("nobody said that it got cold when the stove went out")
	# Put the room and the moods back.
	_state.stove.restore(fire_before)
	if _climate != null:
		_climate.settle(_state.stove.output())
	for index: int in range(_talk.seat_count()):
		if _talk.is_friend(index):
			_talk.mood(index).pohoda = comfort[index]
	await get_tree().process_frame
	return problems


## Test: every sound of the table played, the bell once per call, and the second after the first
## call reached the master bus louder than `SOUND_MIX_FLOOR_DB`.
func _sound_problems(calls: int, capture: AudioEffectCapture, out: Dictionary) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var played: Dictionary = {}
	for sound: StringName in CardTable.SOUNDS:
		played[String(sound)] = int(_card_table.sounds_played.get(sound, 0))
		if played[String(sound)] == 0:
			problems.append("the sound %s never played" % sound)
	out["sounds_played"] = played
	out["card_calls"] = calls
	if calls == 0 or int(played["bell"]) != calls:
		problems.append("the bell rang %d times for %d calls" % [played["bell"], calls])
	var frames: PackedVector2Array = capture.get_buffer(capture.get_frames_available())
	var peak: float = 0.0
	for frame: Vector2 in frames:
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
	out["sound_mix_frames"] = frames.size()
	out["sound_mix_peak_db"] = snappedf(linear_to_db(peak), 0.1) if peak > 0.0 else -200.0
	if peak < db_to_linear(SOUND_MIX_FLOOR_DB):
		problems.append("after the first call the mix peaked at %.1f dB over %d frames, below %.0f dB" \
				% [float(out["sound_mix_peak_db"]), frames.size(), SOUND_MIX_FLOOR_DB])
	return problems


## Test helper: pulls the lid of the card box the way the mouse does, by view rays through pixels.
## The button goes down on the middle of the cover, then the pointer moves `steps` times towards the
## pixel of a point 14 cm above it, `share` of the way there, one frame between steps. With
## `stop_when_open` it stops once the game is open. Returns the steps made, or -1 when the press did
## not take hold of the lid.
func _pull_lid(steps: int, share: float, stop_when_open: bool) -> int:
	var target: Dictionary = _card_table.target_of_kind("box")
	if not bool(target.get("drag", false)):
		return -1
	var camera: Camera3D = _player.active_camera()
	var start: Vector2 = camera.unproject_position(_aim_of(target))
	var end: Vector2 = camera.unproject_position((target["pos"] as Vector3) + Vector3.UP * 0.14)
	if String(_card_table.pick(camera.project_ray_origin(start), camera.project_ray_normal(start)).get("kind", "")) != "box":
		_pick_misses += 1
	if not _card_table.drag_start(camera.project_ray_origin(start), camera.project_ray_normal(start)):
		return -1
	_card_table.drag_to(camera.project_ray_origin(start), camera.project_ray_normal(start))
	await _frames(1)
	for step: int in range(1, steps + 1):
		var pixel: Vector2 = start.lerp(end, share * float(step) / float(steps))
		_card_table.drag_to(camera.project_ray_origin(pixel), camera.project_ray_normal(pixel))
		await _frames(1)
		if stop_when_open and _card_table.is_open():
			return step
	return steps


## Test helper, right after a score was written: the pencil goes over the pad (shot
## `e_pencil_writing`) and comes back home. The times hold at `pace` 1 and faster: the flight takes
## 0.25 s / pace, the pencil stays 0.6 s, the way back takes 0.3 s / pace.
func _check_pencil(out: Dictionary) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var pencil: Node3D = _card_table._pencil
	await _seconds(0.35)
	var off: Vector3 = pencil.global_position - _card_table._pad.global_position
	var flat: float = Vector2(off.x, off.z).length()
	out["pencil_pad_m"] = snappedf(flat, 0.001)
	if flat >= 0.08:
		problems.append("the pencil did not go to the pad (%.3f m from its middle)" % flat)
	await _shot("e_pencil_writing", true)
	await _seconds(1.6)
	var home: float = pencil.global_position.distance_to(_card_table._pencil_home().origin)
	out["pencil_home_mm"] = snappedf(home * 1000.0, 0.1)
	if home > 0.002:
		problems.append("the pencil did not come back (%.1f mm from home)" % (home * 1000.0))
	return problems


## Test helper: what is wrong with the game in the open box: every piece shown, inside the base
## (the pad and the rules with all four corners) and not above its rim.
func _pieces_in_box_problems() -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var look: CardBox = _card_table._box_look
	if look == null:
		problems.append("the box has no look of its edition")
		return problems
	var to_box: Transform3D = look.global_transform.affine_inverse()
	var inside: Vector2 = look.cover_half() - Vector2.ONE * (2.0 * CardBox.WALL + CardBox.GAP)
	var rim: float = look.depth() * 0.5 - CardBox.WALL - CardBox.GAP + 0.0015
	var pieces: Array[Array] = [
		[_card_table._sheet, CardTable.SHEET_SIZE * 0.5], [_card_table._pad, CardTable.PAD_SIZE * 0.5],
		[_card_table._pencil, Vector2(CardTable.PENCIL_RADIUS, CardTable.PENCIL_HALF)], [_card_table._bell, Vector2(0.040, 0.040)],
		[_card_table._deck_top, CardArt.CARD_SIZE * 0.5],
	]
	for piece: Array in pieces:
		var node: Node3D = piece[0]
		var half: Vector2 = piece[1]
		if not node.visible:
			problems.append("%s is not shown in the open box" % node.name)
		for corner: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
			var at: Vector3 = to_box * (node.global_transform * Vector3(corner.x * half.x, 0.0, corner.y * half.y))
			if absf(at.x) > inside.x + 0.0005 or absf(at.y) > inside.y + 0.0005 or at.z > rim:
				problems.append("%s is not inside the open box (corner at %s)" % [node.name, at])
				break
	return problems


## Test helper, called every frame while the game comes out of the box (`into` false) or goes back
## (`into` true): no piece may be inside the lid without being inside the base; a piece that has left
## the base (coming out) may not go back into it, one that is in it (going back) may not leave it.
## `seen` keeps per piece whether it has crossed already; `clips` gets one line per new problem.
func _box_clips(seen: Dictionary, clips: PackedStringArray, into: bool) -> void:
	var look: CardBox = _card_table._box_look
	if look == null:
		return
	var half: Vector3 = Vector3(look.cover_half().x, look.cover_half().y, look.depth() * 0.5) - Vector3.ONE * 0.001
	var inner: Vector3 = half - Vector3(CardBox.WALL + CardBox.GAP, CardBox.WALL + CardBox.GAP, 0.0)
	var lid_space: Transform3D = look.lid.global_transform.affine_inverse()
	var base_space: Transform3D = look.base.global_transform.affine_inverse()
	# Each piece by its middle (the origin of the pad, the rules and the bell is at their bottom).
	var pieces: Array[Array] = [[_card_table._sheet, CardTable.SHEET_THICKNESS * 0.5], [_card_table._pad, CardTable.PAD_THICKNESS * 0.5],
			[_card_table._pencil, 0.0], [_card_table._bell, 0.024], [_card_table._deck_top, 0.0]]
	for entry: Array in pieces:
		var piece: Node3D = entry[0]
		if not piece.visible:
			continue
		var middle: Vector3 = piece.global_transform * Vector3(0.0, float(entry[1]), 0.0)
		var in_lid: Vector3 = (lid_space * middle).abs()
		var in_base: Vector3 = (base_space * middle).abs()
		var inside_base: bool = in_base.x < inner.x and in_base.y < inner.y and in_base.z < inner.z
		if in_lid.x < half.x and in_lid.y < half.y and in_lid.z < half.z and not inside_base:
			clips.append("%s inside the lid" % piece.name)
		var crossed: bool = inside_base if into else not inside_base
		if crossed:
			seen[piece] = true
		elif seen.has(piece):
			clips.append("%s %s the base again" % [piece.name, "left" if into else "entered"])
			seen.erase(piece)


## Test helper: what is wrong with the pieces once the game is out: each at its place on the table.
func _pieces_home_problems() -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var homes: Array[Array] = [
		[_card_table._sheet, _card_table._sheet_home()], [_card_table._pad, _card_table._pad_home()],
		[_card_table._pencil, _card_table._pencil_home()], [_card_table._bell, _card_table._bell_rest()],
	]
	for home: Array in homes:
		var node: Node3D = home[0]
		var place: Transform3D = home[1]
		if not node.visible or node.global_position.distance_to(place.origin) > 0.002:
			problems.append("%s did not come to its place on the table" % node.name)
	if not _card_table._pad_labels.visible:
		problems.append("the score pad on the table is blank")
	return problems


## Test helper: the parked open box as a flat thing on the table (see `_table_things`), or {} while
## it is not parked.
func _parked_box() -> Dictionary:
	var look: CardBox = _card_table._box_look
	if look == null or not _card_table.is_open() or _card_table._deck_travel < 1.0:
		return {}
	var at: Vector3 = look.global_position
	var up_print: Vector3 = look.global_basis.y
	return {"name": "parked box", "group": "parked box", "at": Vector2(at.x, at.z),
			"along": Vector2(up_print.x, up_print.z).normalized(), "half": look.cover_half()}


## Test helper: what is wrong with the open rules before the eyes: all of the leaflet in the view and
## its letters by the fold (where the page is farthest from the eyes) at least as big on the screen as
## on the old flat sheet (font size: window height / 45, between 13 and 24).
func _rules_reading_problems(out: Dictionary) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	if not _card_table.rules_shown() or _card_table._read_open < 1.0:
		problems.append("the rules did not open before the eyes")
		return problems
	var camera: Camera3D = _player.active_camera()
	var view: Vector2 = camera.get_viewport().get_visible_rect().size
	var page: Vector2 = CardTable.SHEET_SIZE
	var base: Transform3D = _card_table._sheet_base.global_transform
	var cover: Transform3D = _card_table._sheet_cover.global_transform
	var corners: Array[Vector3] = []
	for side: float in [-0.5, 0.5]:
		corners.append(base * Vector3(page.x, CardTable.READ_BOW, page.y * side))
		corners.append(cover * Vector3(page.x, -CardTable.READ_BOW, page.y * side))
	var spread: Rect2 = Rect2(camera.unproject_position(corners[0]), Vector2.ZERO)
	for corner: Vector3 in corners:
		if camera.is_position_behind(corner):
			problems.append("a corner of the open rules is behind the eyes")
		spread = spread.expand(camera.unproject_position(corner))
	if not Rect2(Vector2.ZERO, view).encloses(spread):
		problems.append("the open rules do not fit into the view (%s in %s)" % [spread, view])
	var fold_px: float = camera.unproject_position(base * Vector3(0.0, 0.0, -page.y * 0.5)).distance_to(
			camera.unproject_position(base * Vector3(0.0, 0.0, page.y * 0.5)))
	var letters: float = float(_card_table.rules_font_px()) * fold_px / float(CardTable.PRINT_PAGE_PX.y) / view.y * 1080.0
	var old_letters: float = float(clampi(int(size.y / 45.0), 13, 24)) / size.y * 1080.0
	out["rules_spread_px"] = spread.size.round()
	out["rules_font_px_1080"] = snappedf(letters, 0.1)
	out["rules_old_font_px_1080"] = snappedf(old_letters, 0.1)
	if letters < old_letters:
		problems.append("the rules read smaller than on the old flat sheet (%.1f px, was %.1f px of 1080)" % [letters, old_letters])
	return problems


## Test helper: sends real input events through the engine, the way the mouse does. The other test
## steps call the game's functions directly, so only this one shows whether the mouse reaches the game.
func _probe_real_input() -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	_probe_input = true
	_probe_events = 0
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await _physics_frames(3)
	var before: Vector3 = _player.view_direction()
	var motion: InputEventMouseMotion = InputEventMouseMotion.new()
	motion.position = size * 0.5
	motion.global_position = motion.position
	motion.relative = Vector2(260.0, 0.0)
	motion.screen_relative = motion.relative
	Input.parse_input_event(motion)
	await _physics_frames(4)
	if before.angle_to(_player.view_direction()) < 0.2:
		problems.append("moving the mouse does not turn the view")
	var seen: int = _probe_events
	var click: InputEventMouseButton = InputEventMouseButton.new()
	click.position = size * 0.5
	click.global_position = click.position
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	Input.parse_input_event(click)
	await _physics_frames(4)
	if _probe_events == seen:
		problems.append("a mouse click does not reach the game")
	_probe_input = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return problems


# --------------------------------------------------------------------------------------------
# The phone
# --------------------------------------------------------------------------------------------

## The phone in the pocket. Its messages call the friends at the table by their names.
func _build_phone() -> void:
	var names: Dictionary[String, String] = {"me": _player.appearance.display_name}
	for index: int in (PHONE_ROLES.size() if not Net.is_on() else 0):
		var friend: PlayerController = _participants.get(LOCAL_PARTICIPANT + 1 + index)
		var friend_name: String = friend.appearance.display_name if friend != null and friend.appearance != null else ""
		names[PHONE_ROLES[index]] = friend_name if not friend_name.is_empty() else PHONE_FALLBACK_NAMES[index]
	var data_dir: String = "user://"
	if not _autotest_dir.is_empty():
		# The test plays with its own photos and scores, never with the player's.
		data_dir = PHONE_TEST_DIR
		for path: String in [PHONE_TEST_DIR.path_join("photos"), PHONE_TEST_DIR]:
			var dir: DirAccess = DirAccess.open(path)
			if dir != null:
				for file_name: String in dir.get_files():
					dir.remove(file_name)
	_phone = PhoneCarry.new()
	_phone.name = "PhoneCarry"
	add_child(_phone)
	_phone.setup(_player, _world, names, data_dir, NetStory.content(_me) if Net.is_on() else {})
	if _start_mode == EveningStart.Mode.ARRIVAL or _start_mode == EveningStart.Mode.ARRIVED:
		# A new evening from the menu: the gallery holds this evening's photos only.
		_phone.device.os.archive_photos()
	if Net.is_on():
		_build_player_threads()
	_phone.notified.connect(_on_phone_notified)
	_phone.aiming_changed.connect(_on_phone_aiming)
	_phone.device.os.photo_subjects = _photo_subjects()
	var see_through: Array[RID] = [_player.get_rid()]
	_phone.device.os.photo_exclude = see_through


## The messages between real players: one thread for each of the others, and one for all when there are more.
func _build_player_threads() -> void:
	var messages: MessageThreads = _phone.device.os.messages
	var others: Array[String] = []
	for participant: int in Net.ids():
		if participant == _me:
			continue
		var role: String = "p%d" % participant
		others.append(role)
		messages.set_role_name(role, Net.name_of(participant))
		var only: Array[String] = [role]
		messages.add_player_thread("pm_%d" % participant, Net.name_of(participant), only)
	if others.size() > 1:
		messages.add_player_thread(MessageThreads.SHARED_THREAD, "Klubovna", others)
	messages.text_sent.connect(_on_text_sent)


func _on_text_sent(thread_id: String, text: String) -> void:
	if mirror:
		net_out.emit(&"sms", [thread_id, text], 0)
	else:
		_pass_text(_me, thread_id, text)


## Host: a message on its way from one player to another, or to all of them.
func _pass_text(from: int, thread_id: String, text: String) -> void:
	var clean: String = MessageThreads.clean_text(text)
	if clean.is_empty():
		return
	for participant: int in Net.ids():
		if participant == from or (thread_id != MessageThreads.SHARED_THREAD and thread_id != "pm_%d" % participant):
			continue
		var at: String = MessageThreads.SHARED_THREAD if thread_id == MessageThreads.SHARED_THREAD else "pm_%d" % from
		if participant == _me:
			_phone.device.os.messages.receive(at, "p%d" % from, clean)
		else:
			_net.tell_player(participant, &"game", &"sms", [at, "p%d" % from, clean])


## What the phone's camera names in a photo: the stove, and the friends by their roles in the messages
## (a point at the height of a seated head, a standing chest, that walks with them).
func _photo_subjects() -> Dictionary[String, Node3D]:
	var subjects: Dictionary[String, Node3D] = {}
	var stove: Dictionary = _room.data.get("stove", {})
	if not stove.is_empty():
		var spot: Marker3D = Marker3D.new()
		spot.name = "PhotoStove"
		_room.add_child(spot)
		spot.global_position = ClubhouseRoom._vec(stove["position"])
		subjects["stove"] = spot
	for index: int in (PHONE_ROLES.size() if not Net.is_on() else 0):
		var friend: PlayerController = _participants.get(LOCAL_PARTICIPANT + 1 + index)
		if friend != null:
			var spot: Marker3D = Marker3D.new()
			spot.name = "PhotoSpot"
			spot.position = Vector3.UP * 1.15
			friend.add_child(spot)
			subjects[PHONE_ROLES[index]] = spot
	return subjects


## The camera mode takes the mouse to turn the view; back on the phone the mouse points again.
func _on_phone_aiming(on: bool) -> void:
	if _autotest_dir.is_empty() and _phone.is_up():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE


## Tab: the phone comes out of the pocket, unless the eyes or the hands are busy.
func _phone_up() -> void:
	var refusal: String = ""
	if _station != null:
		if _station == _arcade:
			refusal = "Od automatu nejdřív odejdi [Esc]"
		elif _station == _record_player:
			refusal = "Od gramofonu nejdřív odejdi [Esc]"
		elif _station == _stove_station:
			refusal = "Od kamen nejdřív odejdi [Esc]"
		elif _station == _tea_station:
			refusal = "Od linky nejdřív odejdi [E]"
		else:
			refusal = "Od počítače nejdřív odejdi [Esc]"
	elif _player.is_focused():
		refusal = "Od karet nejdřív odejdi [F]"
	elif not _state.held_prop(_player.participant_id).is_empty():
		refusal = "S plnýma rukama mobil nevytáhneš"
	elif _player.rig != null and _player.rig.card_hold() != null and _player.rig.card_hold().card != null:
		refusal = "Nejdřív dohraj kartu"
	if not refusal.is_empty():
		_show_notice(refusal)
		return
	_notice_left = 0.0
	_phone.raise()
	_crosshair.visible = false
	_prompt.offset_bottom = PROMPT_BOTTOM_FOCUS
	if _autotest_dir.is_empty():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _phone_down() -> void:
	_phone.lower()
	_crosshair.visible = not _menu.visible
	_prompt.offset_bottom = PROMPT_BOTTOM
	if _autotest_dir.is_empty():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_phone_notified(sender: String, _words: String) -> void:
	_show_notice("Nová zpráva · %s  [Tab]" % sender)


func _show_notice(text: String) -> void:
	_notice = text
	_notice_left = NOTICE_SEC


## --arrival-test: only the start of the evening (step 0 of --autotest).
func _run_arrival_test() -> void:
	DirAccess.make_dir_recursive_absolute(_autotest_dir)
	await _seconds(0.5)
	var out: Dictionary = {}
	var problems: PackedStringArray = await _test_arrival(out)
	print("ARRIVAL_REPORT %s" % JSON.stringify(out))
	print("ARRIVAL_OK" if problems.is_empty() else "ARRIVAL_FAIL %s" % "; ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)


## --station-test: only the arcade, the PC, the vase's new place and the plant (step 10c of --autotest).
func _run_station_test() -> void:
	DirAccess.make_dir_recursive_absolute(_autotest_dir)
	await _seconds(1.0)
	var played: Dictionary = await _play_stations()
	var problems: PackedStringArray = played["problems"]
	played.erase("problems")
	print("STATION_REPORT %s" % JSON.stringify(played))
	print("STATION_OK" if problems.is_empty() else "STATION_FAIL %s" % "; ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)


## --devices-test: the room's controls and the gramophone (step 10d of --autotest).
func _run_devices_test() -> void:
	DirAccess.make_dir_recursive_absolute(_autotest_dir)
	await _seconds(1.0)
	var played: Dictionary = await _play_devices()
	var problems: PackedStringArray = played["problems"]
	played.erase("problems")
	print("DEVICES_REPORT %s" % JSON.stringify(played))
	print("DEVICES_OK" if problems.is_empty() else "DEVICES_FAIL %s" % "; ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)


## Mean brightness of the 3D view (a coarse grid of pixels).
func _view_luma() -> float:
	await RenderingServer.frame_post_draw
	var image: Image = _world.get_texture().get_image()
	var sum: float = 0.0
	var count: int = 0
	for y: int in range(0, image.get_height(), 24):
		for x: int in range(0, image.get_width(), 24):
			sum += image.get_pixel(x, y).get_luminance()
			count += 1
	return sum / float(maxi(count, 1))


## Aims at a control of the room the way a player does and checks what it offers; returns the offered text.
func _visible_rig_meshes(rig: CharacterRig) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var skel: Skeleton3D = rig.get_skeleton() if rig != null else null
	if skel == null:
		return out
	for child: Node in skel.get_children():
		var mi: MeshInstance3D = child as MeshInstance3D
		if mi != null and mi.visible and mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			out.append(String(mi.name))
	return out


func _aim_control(kind: StringName, id: String, distance: float, problems: PackedStringArray) -> String:
	var aim: Array = _controls.zone_aim(kind, id)
	if aim.is_empty():
		problems.append("no zone for %s %s" % [kind, id])
		return ""
	await _stand_and_look(aim[0], aim[1], distance)
	return String(_options(_player).get(VERB_INTERACT, {}).get("text", ""))


## Waits until nothing at the gramophone is on its way: no record, not the hand, the lid or the view.
func _gramophone_settle(problems: PackedStringArray, after: String) -> void:
	await _frames(2)
	if not await _wait_for(func() -> bool: return _record_player.settled(), 6.0):
		problems.append("the gramophone did not come to rest after %s" % after)


## A picture of a record on its way: the record is held where it is while the picture is saved.
func _gramophone_held_shot(shot_name: String) -> void:
	_record_player.hold = true
	await _shot(shot_name, true)
	_record_player.hold = false


## Pulls a record all the way out of its sleeve, the way a player drags it; with `shot_name` a picture on the way.
func _gramophone_pull_out(record_id: int, problems: PackedStringArray, shot_name: String = "") -> void:
	var sleeve_point: Vector2 = _record_player.screen_point_of("sleeve:%d" % record_id)
	_record_player.move_pointer_to(sleeve_point)
	await _frames(2)
	if _record_player.hover != "sleeve:%d" % record_id:
		problems.append("the pointer on the top edge of sleeve %d is over '%s'" % [record_id, _record_player.hover])
	await _gramophone_drag(sleeve_point, sleeve_point + Vector2(0.0, -_record_player.pull_pixels() - 30.0), 24,
			0.6 if not shot_name.is_empty() else -1.0, shot_name)
	if _state.turntable.in_hand != record_id:
		problems.append("dragging up did not pull record %d out of its sleeve (in hand %d)" % [record_id, _state.turntable.in_hand])


func _gramophone_click(target: String) -> void:
	_record_player.move_pointer_to(_record_player.screen_point_of(target))
	await _frames(2)
	_record_player.mouse_button(_mouse_event(MOUSE_BUTTON_LEFT, true))
	await _frames(2)
	_record_player.mouse_button(_mouse_event(MOUSE_BUTTON_LEFT, false))
	await _frames(2)


## Lights the stove the way a player does, standing at its door (`StoveStation`): opens the door, scratches a
## match too slowly once, strikes it, holds it to the paper, shuts the door; the station then lets the player go.
func _light_stove_by_hand(door_open: bool = false) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var station: StoveStation = _stove_station
	if not door_open:
		await _seconds(0.7)                               # the view comes to the door
		await _stove_pull_door(1.0)
	if not _state.stove.door_open:
		problems.append("a pull on the stove's door did not open it")
		return problems
	if not await _wait_for(func() -> bool: return station.box_ready(), 3.0):
		problems.append("the matchbox did not come to the hand")
		return problems
	await _shot("05b_matchbox_in_hand", true)
	# A slow stroke only scratches.
	await _stove_stroke(0.5)
	if station.tries != 1 or station.match_state == StoveStation.MatchState.BURNING:
		problems.append("a slow stroke did not just scratch (tries %d, state %d)" % [station.tries, station.match_state])
	# A fast one lights the match.
	await _stove_stroke(0.04)
	if station.match_state != StoveStation.MatchState.BURNING:
		problems.append("a fast stroke did not light the match")
		return problems
	await _shot("05c_match_burning", true)
	station.move_pointer_to(station.screen_point_of("aside"))
	await _seconds(0.6)
	if _state.stove_lit:
		problems.append("the fire caught with the match away from the paper")
	station.move_pointer_to(station.screen_point_of("paper"))
	await _seconds(0.5)
	await _shot("05d_match_at_paper", true)
	if not await _wait_for(func() -> bool: return _state.stove_lit, StoveFire.PAPER_TAKE_SEC + 2.0):
		problems.append("the match held at the paper did not light the fire")
		return problems
	await _seconds(1.0)
	await _shot("05e_paper_caught", true)
	await _stove_pull_door(-1.0)
	if _state.stove.door_open:
		problems.append("a pull on the open door did not shut it")
	if not await _wait_for(func() -> bool: return _station == null, 4.0):
		problems.append("the player was not let go after the door was shut on the fire")
	for sound: StringName in [&"door_open", &"hinge", &"rattle", &"scratch", &"strike", &"paper_catch", &"door_shut"]:
		if int(station.sounds_played.get(sound, 0)) < 1:
			problems.append("the sound '%s' was not played at the stove" % sound)
	return problems


func _stove_click(target: String) -> void:
	_stove_station.move_pointer_to(_stove_station.screen_point_of(target))
	await _frames(2)
	_stove_station.mouse_button(_mouse_event(MOUSE_BUTTON_LEFT, true))
	await _frames(2)
	_stove_station.mouse_button(_mouse_event(MOUSE_BUTTON_LEFT, false))
	await _frames(2)


## Takes the stove's door and pulls it by `share` of its whole swing (negative = towards shut), then lets go.
func _stove_pull_door(share: float) -> void:
	var from: Vector2 = _stove_station.screen_point_of("door")
	_stove_station.move_pointer_to(from)
	await _frames(2)
	_stove_station.mouse_button(_mouse_event(MOUSE_BUTTON_LEFT, true))
	var travel: Vector2 = _stove_station.door_pull() * share
	var began: int = Time.get_ticks_msec()
	var done: float = 0.0
	while done < 1.0:
		await _frames(1)
		done = clampf(float(Time.get_ticks_msec() - began) / 450.0, 0.0, 1.0)
		_stove_station.move_pointer_to(from + travel * done)
	await _seconds(0.35)
	_stove_station.mouse_button(_mouse_event(MOUSE_BUTTON_LEFT, false))
	await _frames(2)


## A stroke of the match along the box's striking side that takes `seconds` (by the clock, not by frames: the
## hand game times the stroke).
func _stove_stroke(seconds: float) -> void:
	var from: Vector2 = _stove_station.screen_point_of("box")
	var to: Vector2 = _stove_station.screen_point_of("box_end")
	_stove_station.move_pointer_to(from)
	await _frames(2)
	_stove_station.mouse_button(_mouse_event(MOUSE_BUTTON_LEFT, true))
	var began: int = Time.get_ticks_msec()
	var share: float = 0.0
	while share < 1.0:
		await _frames(1)
		share = clampf(float(Time.get_ticks_msec() - began) / (seconds * 1000.0), 0.0, 1.0)
		_stove_station.move_pointer_to(from.lerp(to, share))
	_stove_station.mouse_button(_mouse_event(MOUSE_BUTTON_LEFT, false))
	await _frames(2)


## Drags the gramophone's pointer from `from` to `to` in small steps with the left button held.
func _gramophone_drag(from: Vector2, to: Vector2, steps: int, pause_at: float = -1.0, shot_name: String = "") -> void:
	_record_player.move_pointer_to(from)
	await _frames(2)
	_record_player.mouse_button(_mouse_event(MOUSE_BUTTON_LEFT, true))
	for step: int in range(1, steps + 1):
		var share: float = float(step) / float(steps)
		_record_player.move_pointer_to(from.lerp(to, share))
		await _frames(1)
		if pause_at > 0.0 and absf(share - pause_at) < 0.5 / float(steps):
			await _shot(shot_name, true)
	_record_player.mouse_button(_mouse_event(MOUSE_BUTTON_LEFT, false))
	await _frames(2)


static func _mouse_event(button: MouseButton, pressed: bool) -> InputEventMouseButton:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	return event


func _play_devices() -> Dictionary:
	var problems: PackedStringArray = PackedStringArray()
	var out: Dictionary = {}
	if _controls == null or _record_player == null or _room.devices == null:
		problems.append("the room's controls are missing (controls %s, gramophone %s)" % [_controls != null, _record_player != null])
		out["problems"] = problems
		return out
	var devices: RoomDevices = _room.devices
	var tt: TurntableState = _state.turntable

	# 1. The light switch: each rocker switches its light; with every light off the room is dark but not black.
	var offered: String = await _aim_control(InteractZone.KIND_LIGHT_SWITCH, "fairy", 0.9, problems)
	if offered != "Zhasnout světýlka":
		problems.append("the switch's right rocker offers '%s', not Zhasnout světýlka" % offered)
	await _shot("d01_switch", true)
	var lit: float = await _view_luma()
	_act(_player, VERB_INTERACT)
	await _seconds(0.5)
	var fairy_off: float = await _view_luma()
	out["luma_switch_view"] = [snappedf(lit, 0.001), snappedf(fairy_off, 0.001)]
	if _room.get_light_level("fairy") > 0.001 or devices.state_of("switch_fairy") != "off":
		problems.append("the fairy lights did not go off (level %.2f, rocker %s)" % [_room.get_light_level("fairy"), devices.state_of("switch_fairy")])
	if fairy_off > lit - 0.003:
		problems.append("switching the fairy lights off did not darken the view (%.3f -> %.3f)" % [lit, fairy_off])
	offered = await _aim_control(InteractZone.KIND_LIGHT_SWITCH, "pendant", 0.9, problems)
	if offered != "Zhasnout lampu nad stolem":
		problems.append("the switch's left rocker offers '%s', not Zhasnout lampu nad stolem" % offered)
	_act(_player, VERB_INTERACT)
	offered = await _aim_control(InteractZone.KIND_FLOOR_LAMP, "", 1.3, problems)
	if offered != "Zhasnout stojací lampu":
		problems.append("the floor lamp offers '%s', not Zhasnout stojací lampu" % offered)
	_act(_player, VERB_INTERACT)
	await _seconds(0.6)
	_move_player(Vector3(0.0, 0.0, 2.2), Vector3(0.0, 0.0, -1.0))
	await _physics_frames(3)
	_player.look_at_point(Vector3(0.0, 1.0, -2.0))
	await _seconds(DARK_EYES_SEC + 0.4)          # the eyes get used to the dark
	await _shot("d02_lights_off")
	var dark: float = await _view_luma()
	_state.request_toggle_switch(LOCAL_PARTICIPANT, "pendant")
	_state.request_toggle_switch(LOCAL_PARTICIPANT, "fairy")
	_state.request_toggle_switch(LOCAL_PARTICIPANT, "floor_lamp")
	await _seconds(0.6)
	await _shot("d02b_lights_on")
	var bright: float = await _view_luma()
	out["luma_room"] = {"lights_off": snappedf(dark, 0.001), "lights_on": snappedf(bright, 0.001)}
	if dark > bright * 0.8:
		problems.append("with the lights off the room is not darker (%.3f against %.3f)" % [dark, bright])
	if dark < 0.012:
		problems.append("with the lights off the room is black (%.3f)" % dark)
	for light_id: String in ["pendant", "fairy", "floor_lamp"]:
		if _room.get_light_level(light_id) < 0.999:
			problems.append("%s did not come back on (%.2f)" % [light_id, _room.get_light_level(light_id)])

	# 2. The sockets: unplugging the neon puts it out, plugging it in brings it back (with its flicker).
	offered = await _aim_control(InteractZone.KIND_SOCKET, "neon", 0.8, problems)
	if offered != "Odpojit neon":
		problems.append("the neon's socket offers '%s', not Odpojit neon" % offered)
	_act(_player, VERB_INTERACT)
	await _seconds(0.5)
	if devices.state_of("plug_neon") != "out" or _room.get_light_level("neon") > 0.001:
		problems.append("the neon's plug did not come out (plug %s, level %.2f)" % [devices.state_of("plug_neon"), _room.get_light_level("neon")])
	# The cable stays on its plug: with the plug on the floor and back in the socket.
	var cable_gap: float = devices.riser_end("riser_neon").distance_to(devices.plug_cable_end("plug_neon"))
	if not devices.part("riser_neon").visible or cable_gap > 0.002 or devices.plug_cable_end("plug_neon").y > 0.05:
		problems.append("the neon's cable ends %.3f m from its plug lying on the floor (plug's end %.3f m up)" % [
				cable_gap, devices.plug_cable_end("plug_neon").y])
	await _shot("d03_socket_out", true)
	_act(_player, VERB_INTERACT)
	await _seconds(0.15)
	var flicker: float = _room.get_light_level("neon")
	await _seconds(0.8)
	if _room.get_light_level("neon") < 0.999 or devices.state_of("plug_neon") != "in":
		problems.append("the neon did not come back on when plugged in (%.2f)" % _room.get_light_level("neon"))
	cable_gap = devices.riser_end("riser_neon").distance_to(devices.plug_cable_end("plug_neon"))
	if cable_gap > 0.002 or devices.plug_cable_end("plug_neon").y < 0.2:
		problems.append("the neon's cable ends %.3f m from its plug in the socket" % cable_gap)
	out["neon_cable_gap_m"] = snappedf(cable_gap, 0.0001)
	out["neon_level_while_flickering"] = snappedf(flicker, 0.01)
	offered = await _aim_control(InteractZone.KIND_SOCKET, "floor_lamp", 0.8, problems)
	if offered != "Odpojit stojací lampu":
		problems.append("the floor lamp's socket offers '%s', not Odpojit stojací lampu" % offered)
	_act(_player, VERB_INTERACT)
	await _seconds(0.4)
	if _room.get_light_level("floor_lamp") > 0.001:
		problems.append("unplugging the floor lamp did not put it out")
	await _aim_control(InteractZone.KIND_FLOOR_LAMP, "", 1.3, problems)
	var lamp_options: Dictionary[StringName, Dictionary] = _options(_player)
	if String(lamp_options.get(VERB_INFO, {}).get("text", "")) != "Lampa není zapojená":
		problems.append("the unplugged lamp does not say it is not plugged in (%s)" % _prompt_text(lamp_options))
	_state.request_toggle_plug(LOCAL_PARTICIPANT, "floor_lamp")
	await _seconds(0.4)
	for sound: StringName in [&"light_switch", &"pull_cord", &"plug_in", &"plug_out", &"neon_on"]:
		if int(_controls.sounds_played.get(sound, 0)) == 0:
			problems.append("the room did not play %s" % sound)

	# 3. The chest: the bottom drawer opens and holds the dusty record.
	offered = await _aim_control(InteractZone.KIND_DRAWER, "2", 1.1, problems)
	if offered != "Otevřít spodní šuplík":
		problems.append("the bottom drawer offers '%s', not Otevřít spodní šuplík" % offered)
	_act(_player, VERB_INTERACT)
	await _seconds(0.7)
	var open_pose: Transform3D = devices.pose("drawer_2", "open")
	var closed_pose: Transform3D = devices.pose("drawer_2", "closed")
	if devices.part_transform("drawer_2").origin.distance_to(open_pose.origin) > 0.005:
		problems.append("the bottom drawer did not slide open")
	# Open means out of the chest (the drawer's +z), not along the wall.
	var slide: Vector3 = open_pose.origin - closed_pose.origin
	var outwards: float = slide.dot(closed_pose.basis.z.normalized())
	out["drawer_slide_m"] = [snappedf(outwards, 0.001), snappedf(slide.length(), 0.001)]
	if outwards < 0.25 or outwards < slide.length() - 0.01:
		problems.append("the bottom drawer slides %.2f m out of the chest of %.2f m (not straight out)" % [outwards, slide.length()])
	var aim: Array = _controls.zone_aim(InteractZone.KIND_DUSTY_RECORD)
	await _stand_and_look(aim[0], aim[1], 0.9)
	await _shot("d04_drawer_open", true)
	offered = String(_options(_player).get(VERB_INTERACT, {}).get("text", ""))
	if offered != "Vzít starou desku":
		problems.append("the open bottom drawer offers '%s', not Vzít starou desku" % offered)
	_act(_player, VERB_INTERACT)
	await _seconds(0.3)
	if not _state.dusty_record_found or not tt.tray.has(VinylRecords.DUSTY):
		problems.append("the dusty record did not go into the crate (found %s, tray %s)" % [_state.dusty_record_found, tt.tray])
	# The top drawer opens and shuts the same way (from its own zone).
	offered = await _aim_control(InteractZone.KIND_DRAWER, "0", 1.1, problems)
	if offered != "Otevřít horní šuplík":
		problems.append("the top drawer offers '%s', not Otevřít horní šuplík" % offered)
	_act(_player, VERB_INTERACT)
	await _seconds(0.7)
	if devices.part_transform("drawer_0").origin.distance_to(devices.pose("drawer_0", "open").origin) > 0.005:
		problems.append("the top drawer did not slide open")
	# The open drawer's front came 30 cm closer: aim at it again, the way a player follows it with their eyes.
	offered = await _aim_control(InteractZone.KIND_DRAWER, "0", 1.1, problems)
	if offered != "Zavřít horní šuplík":
		problems.append("the open top drawer offers '%s', not Zavřít horní šuplík" % offered)
	_state.request_toggle_drawer(LOCAL_PARTICIPANT, 2)
	_state.request_toggle_drawer(LOCAL_PARTICIPANT, 0)
	await _seconds(0.6)
	for sound: StringName in [&"drawer_open", &"drawer_close"]:
		if int(_controls.sounds_played.get(sound, 0)) == 0:
			problems.append("the chest did not play %s" % sound)

	# 4. The gramophone: step up (close to the komoda, inside the focus camera's retreat), pull a record out of its sleeve, lay it on, start, swing the arm, lower the needle.
	offered = await _aim_control(InteractZone.KIND_GRAMOPHONE, "", 0.58, problems)
	if offered != "Ke gramofonu":
		problems.append("the gramophone offers '%s', not Ke gramofonu" % offered)
	if not _act(_player, VERB_INTERACT) or _station != _record_player:
		problems.append("E did not step up to the gramophone")
	await _seconds(1.0)
	var visible_at_gramophone: PackedStringArray = _visible_rig_meshes(_player.rig)
	if not visible_at_gramophone.is_empty():
		problems.append("the player body is visible at the gramophone (%s)" % ", ".join(visible_at_gramophone))
	await _shot("d05_gramophone", true)
	# From here to the end of the gramophone's part every frame is checked: the record cuts through nothing.
	var probe: RecordClipProbe = RecordClipProbe.new()
	probe.name = "RecordClipProbe"
	add_child(probe)
	probe.setup(_room, _record_player)
	out["record_probe_triangles"] = probe.triangle_count
	out["record_probe_watches"] = [probe.subjects().x, probe.subjects().y]
	var carry: float = RecordPlayer.CARRY_HEIGHT
	var deck: Vector3 = ClubhouseRoom._vec(_room.data["turntable"]["platter"])
	probe.phase = "standing in the crate"
	await _frames(3)
	# A record let go half way out slides back into its sleeve.
	probe.phase = "pulling out"
	var record_id: int = VinylRecords.EVENING
	var sleeve_point: Vector2 = _record_player.screen_point_of("sleeve:%d" % record_id)
	_record_player.move_pointer_to(sleeve_point)
	await _frames(2)
	await _gramophone_drag(sleeve_point, sleeve_point + Vector2(0.0, -_record_player.pull_pixels() * 0.5), 12)
	await _gramophone_settle(problems, "half a pull")
	if tt.in_hand >= 0 or not tt.tray.has(record_id):
		problems.append("a record let go half way out did not slide back into its sleeve (in hand %d, tray %s)" % [tt.in_hand, tt.tray])
	# Pulled all the way it leaves the sleeve through its open top and tips flat into the hand above the crate.
	await _gramophone_pull_out(record_id, problems, "d06_pulling_out")
	await _seconds(RecordPlayer.TAKE_SEC * 0.25)
	await _gramophone_held_shot("d06b_tipping_flat")
	await _gramophone_settle(problems, "pulling the record out")
	var disc: MeshInstance3D = _record_player.get_node("Record%d" % record_id) as MeshInstance3D
	if not disc.visible or absf(_record_player.hand_point().y - carry) > 0.002:
		problems.append("the record pulled out is not in the hand above the crate (shown %s, at %s)" % [disc.visible, _record_player.hand_point()])
	# Carried round the open lid: towards the wall behind the deck, past the deck's right end, and to the front.
	probe.phase = "carrying"
	for place: Vector3 in [Vector3(deck.x, carry, -0.25), Vector3(0.30, carry, 0.0), Vector3(-0.30, carry, 0.16)]:
		_record_player.move_pointer_to(_record_player.screen_point_at(place))
		await _gramophone_settle(problems, "carrying the record")
		if place.z < -0.2:
			out["hand_at_the_lid"] = _record_player.hand_point()
			await _shot("d07b_carried_to_the_lid", true)
	# In the hand it turns over: next to the lid only after it has come forward, clear of the lid.
	probe.phase = "turning over in the hand"
	_record_player.move_pointer_to(_record_player.screen_point_at(Vector3(deck.x, carry, -0.25)))
	await _gramophone_settle(problems, "carrying the record to the lid")
	for turn: int in range(2):
		_record_player.key(_key_event(KEY_F))
		if turn == 0:
			await _seconds(0.13 + RecordPlayer.FLIP_SEC * 0.45)
			await _gramophone_held_shot("d07c_turning_in_the_hand")
		await _gramophone_settle(problems, "turning the record over in the hand")
		if tt.side != 1 - turn:
			problems.append("F did not turn the record in the hand over (turn %d, side %d)" % [turn, tt.side])
	# Over the spindle it comes down to the platter.
	probe.phase = "over the spindle"
	_record_player.move_pointer_to(_record_player.screen_point_of("spindle"))
	await _gramophone_settle(problems, "carrying the record over the spindle")
	var hovering: Vector3 = _record_player.hand_point()
	out["hand_over_the_spindle"] = hovering
	if hovering.y > carry - 0.1 or Vector2(hovering.x - deck.x, hovering.z - deck.z).length() > 0.002:
		problems.append("over the spindle the record did not come down to the platter (at %s)" % hovering)
	await _shot("d07_record_in_hand", true)
	if _record_player.hint() != "Položit desku na talíř":
		problems.append("over the platter the hint is '%s'" % _record_player.hint())
	# The lid cannot shut on a record in the hand: the record steps aside over the crate first and waits there.
	probe.phase = "the lid with a record in the hand"
	await _gramophone_click("lid")
	await _gramophone_settle(problems, "shutting the lid with a record in the hand")
	if tt.lid_open:
		problems.append("the lid did not shut while a record is in the hand")
	_record_player.move_pointer_to(_record_player.screen_point_at(Vector3(deck.x, carry, deck.z)))
	await _gramophone_settle(problems, "pointing at the shut lid with a record in the hand")
	var waiting: Vector3 = _record_player.hand_point()
	out["hand_while_the_lid_is_shut"] = waiting
	if waiting.x > deck.x - 0.25:
		problems.append("with the lid shut the record in the hand does not wait over the crate (at %s)" % waiting)
	await _shot("d07d_record_waits_by_the_shut_lid", true)
	await _gramophone_click("lid")
	await _gramophone_settle(problems, "opening the lid with a record in the hand")
	if not tt.lid_open:
		problems.append("the lid did not open again while a record is in the hand")
	# A click on the platter from a distance: the record goes over the spindle and down by itself.
	probe.phase = "laying on the platter"
	_record_player.move_pointer_to(_record_player.screen_point_at(Vector3(-0.30, carry, 0.16)))
	await _gramophone_settle(problems, "carrying the record to the front")
	await _gramophone_click("platter")
	if tt.on_platter != record_id:
		problems.append("clicking the platter did not lay the record on it")
	await _gramophone_settle(problems, "laying the record on")
	if int(_record_player.sounds_played.get(&"record_place", 0)) != 1:
		problems.append("laying the record on played its sound %d times" % int(_record_player.sounds_played.get(&"record_place", 0)))
	probe.phase = "playing"
	await _gramophone_click("button")
	await _seconds(1.2)
	if not tt.motor_on or tt.platter_speed < 0.99:
		problems.append("the start button did not bring the platter up to speed (%.2f)" % tt.platter_speed)
	var arm_from: Vector2 = _record_player.screen_point_of("arm")
	_record_player.move_pointer_to(arm_from)
	await _frames(2)
	if _record_player.hover != "arm":
		problems.append("the pointer on the headshell is over '%s'" % _record_player.hover)
	await _gramophone_drag(arm_from, _record_player.screen_point_at_radius(0.1415), 20)
	out["arm_radius_after_drag"] = snappedf(tt.arm_radius, 0.001)
	if absf(tt.arm_radius - 0.1415) > 0.006 or tt.needle_height < 1.0:
		problems.append("dragging the arm did not leave it raised over the record's start (r %.3f)" % tt.arm_radius)
	await _gramophone_click("cue")
	await _seconds(TurntableState.CUE_DOWN_SEC + 2.6)
	if not tt.playing():
		problems.append("lowering the needle did not start the music (zone %s)" % tt.zone())
	# The music keeps to the groove: four looks half a second apart (no screenshot in between: saving one stalls
	# the game for a moment, and the music is put back on the groove only after that).
	var music: AudioStreamPlayer3D = _record_player.get_node("Music") as AudioStreamPlayer3D
	var drifts: Array[float] = []
	for _look: int in range(4):
		await _seconds(0.5)
		drifts.append(snappedf(_record_player.music_drift(), 0.01))
	out["music_drift_s"] = drifts
	out["music_at_s"] = [snappedf(music.get_playback_position(), 0.01), snappedf(tt.track_time(), 0.01)]
	if not music.playing or drifts.max() > 0.4:
		problems.append("the music does not follow the groove (playing %s, drift %s s)" % [music.playing, drifts])
	await _shot("d08_playing", true)
	await _seconds(float(RecordPlayer.MUSIC_SETTLE_MSEC) / 1000.0 + 0.3)
	out["music_drift_after_shot_s"] = snappedf(_record_player.music_drift(), 0.01)
	out["music_resyncs"] = _record_player.music_resyncs
	if _record_player.music_drift() > 0.4:
		problems.append("after a stalled frame the music did not get back on the groove (drift %.2f s)" % _record_player.music_drift())
	if not _record_player.prompt().begins_with("Hraje: %s" % VinylRecords.track(record_id, 0)):
		problems.append("the prompt does not say what plays (%s)" % _record_player.prompt())
	# Esc steps back from the gramophone while the record plays on; the room says what plays; E steps up again.
	_leave_station()
	await _seconds(1.0)
	if _station != null or not music.playing or not tt.playing():
		problems.append("stepping back from the gramophone stopped the music (station %s, playing %s)" % [_station != null, music.playing])
	await _aim_control(InteractZone.KIND_GRAMOPHONE, "", 1.0, problems)
	var room_info: String = String(_options(_player).get(VERB_INFO, {}).get("text", ""))
	out["gramophone_info_while_playing"] = room_info
	if room_info != "Hraje: %s" % VinylRecords.track(record_id, 0):
		problems.append("away from the gramophone the room does not say what plays ('%s')" % room_info)
	if not _act(_player, VERB_INTERACT) or _station != _record_player:
		problems.append("E did not step up to the playing gramophone again")
	await _seconds(1.0)
	# The end of the side (the test skips the middle: the needle is put just before the music's end).
	tt.arm_radius = tt.music_out + 0.0008
	var ended: bool = await _wait_for(func() -> bool: return tt.returning, TurntableState.RUNOUT_SEC + TurntableState.REVOLUTION_SEC * 3.0 + 3.0)
	if not ended:
		problems.append("the side did not run out into the locked groove and return the arm (zone %s)" % tt.zone())
	if not await _wait_for(func() -> bool: return tt.at_rest() and not tt.returning, TurntableState.ARM_RETURN_SEC + 1.0):
		problems.append("the arm did not come back to its rest")
	await _seconds(TurntableState.SPIN_DOWN_SEC + 0.3)
	if tt.motor_on or tt.platter_speed > 0.0:
		problems.append("the motor did not stop after the side (on %s, speed %.2f)" % [tt.motor_on, tt.platter_speed])
	if music.playing:
		problems.append("the music still plays after the side ended")

	# 5. Side B: turn the record over on the platter, play it briefly.
	probe.phase = "turning over on the platter"
	await _gramophone_settle(problems, "the end of side A")
	_record_player.key(_key_event(KEY_F))
	await _seconds(RecordPlayer.FLIP_SEC * 0.45)
	await _gramophone_held_shot("d09a_turning_over")
	await _gramophone_settle(problems, "turning the record over")
	if tt.platter_side() != 1:
		problems.append("F did not turn the record over")
	await _shot("d09_side_b", true)
	probe.phase = "playing side B"
	await _gramophone_click("button")
	await _gramophone_drag(_record_player.screen_point_of("arm"), _record_player.screen_point_at_radius(0.140), 20)
	await _gramophone_click("cue")
	await _seconds(TurntableState.CUE_DOWN_SEC + 2.6)
	if not tt.playing() or music.stream == null or music.stream.resource_path != VinylRecords.file(record_id, 1):
		problems.append("side B does not play its own piece (%s)" % (music.stream.resource_path if music.stream != null else "nothing"))
	# A second record comes out while the first plays: both show, the music goes on, and the platter is taken.
	probe.phase = "a second record in the hand"
	var second: int = VinylRecords.DUSTY
	await _gramophone_pull_out(second, problems)
	await _gramophone_settle(problems, "pulling a second record out")
	var second_disc: MeshInstance3D = _record_player.get_node("Record%d" % second) as MeshInstance3D
	if not second_disc.visible or not disc.visible:
		problems.append("with a second record in the hand not both records show (in the hand %s, on the platter %s)" % [
				second_disc.visible, disc.visible])
	if not tt.playing() or tt.platter_side() != 1 or music.stream.resource_path != VinylRecords.file(record_id, 1):
		problems.append("pulling a second record out changed what plays (playing %s, side %d)" % [tt.playing(), tt.platter_side()])
	_record_player.move_pointer_to(_record_player.screen_point_of("spindle"))
	await _gramophone_settle(problems, "carrying the second record over the platter")
	if _record_player.hint() != "Na talíři už deska je" or absf(_record_player.hand_point().y - carry) > 0.002:
		problems.append("over the taken platter the second record's hint is '%s' and it is at %s" % [
				_record_player.hint(), _record_player.hand_point()])
	await _shot("d09c_second_record", true)
	_record_player.key(_key_event(KEY_F))
	await _gramophone_settle(problems, "turning the second record over")
	if tt.side != 1 or tt.platter_side() != 1 or not tt.playing():
		problems.append("turning the record in the hand over touched the playing one (hand side %d, platter side %d, playing %s)" % [
				tt.side, tt.platter_side(), tt.playing()])
	await _gramophone_click("sleeve:%d" % second)
	if tt.in_hand >= 0 or not tt.tray.has(second):
		problems.append("clicking its sleeve did not put the second record back (tray %s)" % [tt.tray])
	await _gramophone_settle(problems, "putting the second record back")
	# Lift the needle, swing the arm home, take the record off and put it back into its sleeve.
	await _gramophone_click("cue")
	await _seconds(0.5)
	await _gramophone_drag(_record_player.screen_point_of("arm"), _record_player.screen_point_at_radius(0.30), 20)
	await _gramophone_click("button")
	probe.phase = "taking off the platter"
	await _gramophone_click("platter")
	if tt.in_hand != record_id:
		problems.append("clicking the record with the arm home did not lift it (in hand %d, rest %s)" % [tt.in_hand, tt.at_rest()])
	await _gramophone_settle(problems, "lifting the record")
	probe.phase = "putting back into the sleeve"
	await _gramophone_click("sleeve:%d" % record_id)
	if tt.in_hand >= 0 or not tt.tray.has(record_id):
		problems.append("clicking the sleeve did not put the record back (tray %s)" % [tt.tray])
	await _seconds(0.25)
	await _gramophone_held_shot("d09d_going_back")
	await _gramophone_settle(problems, "putting the record back")

	# 6. The lid and the plug: a shut lid covers the deck; without power the platter does not turn.
	probe.phase = "lid"
	await _gramophone_click("lid")
	await _gramophone_settle(problems, "shutting the lid")
	_record_player.move_pointer_to(_record_player.screen_point_of("spindle"))
	await _frames(2)
	if tt.lid_open or _record_player.hover != "lid":
		problems.append("the lid did not shut over the deck (open %s, pointer over %s)" % [tt.lid_open, _record_player.hover])
	await _shot("d10_lid_shut", true)
	await _gramophone_click("lid")
	_state.request_toggle_plug(LOCAL_PARTICIPANT, "gramophone")
	await _seconds(0.7)
	await _gramophone_click("button")
	await _seconds(1.0)
	if tt.platter_speed > 0.0:
		problems.append("the platter turns without power (%.2f)" % tt.platter_speed)
	_record_player.move_pointer_to(_record_player.screen_point_of("button"))
	await _frames(2)
	if not _record_player.hint().ends_with("(gramofon není zapojený)"):
		problems.append("the unplugged start button does not say so (%s)" % _record_player.hint())
	await _gramophone_click("button")
	_state.request_toggle_plug(LOCAL_PARTICIPANT, "gramophone")
	for sound: StringName in [&"sleeve_slide", &"record_place", &"tt_button", &"tt_needle_drop", &"tt_needle_lift", &"tt_runout_click",
			&"tt_arm_return", &"record_flip", &"tt_lid"]:
		if int(_record_player.sounds_played.get(sound, 0)) == 0:
			problems.append("the gramophone did not play %s" % sound)
	out["gramophone_sounds"] = _record_player.sounds_played
	# Stepping away with a record in the hand: it goes back into its sleeve by itself.
	probe.phase = "stepping away with a record in the hand"
	await _gramophone_settle(problems, "the lid and the plug")
	await _gramophone_pull_out(VinylRecords.ROCK, problems)
	await _gramophone_settle(problems, "pulling the last record out")
	_leave_station()
	var went_back: bool = await _wait_for(func() -> bool: return tt.in_hand < 0 and _record_player.settled(), 6.0)
	if not went_back or not tt.tray.has(VinylRecords.ROCK):
		problems.append("a record left in the hand did not go back into its sleeve (in hand %d, tray %s)" % [tt.in_hand, tt.tray])
	await _frames(3)
	out["record_frames_checked"] = probe.frames_checked
	out["record_clips"] = probe.report()
	for clip: Dictionary in probe.report():
		problems.append("%s cuts %.1f mm into %s while %s (%d frames, at %s in the turntable's frame)" % [
				clip["what"], float(clip["depth_mm"]), clip["with"], clip["phase"], int(clip["frames"]), clip["at"]])
	probe.queue_free()
	await _seconds(0.6)
	if _station != null or _player.is_focused():
		problems.append("Esc did not step back from the gramophone")
	var visible_after_gramophone: PackedStringArray = _visible_rig_meshes(_player.rig)
	if not visible_after_gramophone.has("Char_Body") or visible_after_gramophone.has("Char_Head"):
		problems.append("after leaving the gramophone FP visibility was not restored (%s)" % ", ".join(visible_after_gramophone))

	# 7. The view out of the window: the winter night outside (the curtains drawn back first, as a player would;
	# the full autotest closes them in an earlier step).
	var window: Dictionary = _room.data.get("window", {})
	if _state.curtains_closed:
		_state.request_toggle_curtains(LOCAL_PARTICIPANT)
		await _seconds(CURTAIN_SEC + 0.3)
	if not window.is_empty():
		await _stand_and_look(ClubhouseRoom._vec(window["center"]), ClubhouseRoom._vec(window["normal"]), 1.4)
		await _seconds(0.4)
		await _shot("d11_window")
		# The middle of each of the six panes (the bars cross in the window's middle); the bluest one counts.
		var center: Vector3 = ClubhouseRoom._vec(window["center"])
		var normal: Vector3 = ClubhouseRoom._vec(window["normal"])
		var side: Vector3 = normal.cross(Vector3.UP).normalized()
		var outside: Color = Color.BLACK
		var best: float = -INF
		for column: float in [-0.25, 0.25]:
			for row: float in [-0.33, 0.0, 0.33]:
				var pane: Vector3 = center + side * column * float(window["width"]) + Vector3.UP * row * float(window["height"]) - normal * 0.02
				var seen: Color = await _view_patch(pane, 20)
				if seen.b - seen.r + seen.get_luminance() > best:
					best = seen.b - seen.r + seen.get_luminance()
					outside = seen
		out["window_rgb"] = _rgb(outside)
		if outside.b < outside.r or outside.get_luminance() < 0.04:
			problems.append("the window does not show the snowy night outside (rgb %s)" % [_rgb(outside)])
	out["problems"] = problems
	return out


static func _key_event(code: Key, pressed: bool = true, unicode: int = 0) -> InputEventKey:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	event.unicode = unicode
	return event


## A letter key as the keyboard sends it (upper-case letters only).
static func _letter_event(letter: String) -> InputEventKey:
	var code: Key = (int(KEY_A) + letter.unicode_at(0) - "A".unicode_at(0)) as Key
	return _key_event(code, true, letter.to_lower().unicode_at(0))


## The PC's pointer to a pixel of its screen, moved the way the mouse moves it (relative motion).
func _pc_point(pixel: Vector2) -> void:
	_pc.mouse_motion((pixel - _pc.os.cursor) / RetroPc.POINTER_SPEED)


func _pc_press(down: bool) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	_pc.mouse_button(event)


func _pc_click(pixel: Vector2) -> void:
	_pc_point(pixel)
	_pc_press(true)
	_pc_press(false)
	await _frames(2)


func _pc_double(pixel: Vector2) -> void:
	_pc_point(pixel)
	for _i: int in range(2):
		_pc_press(true)
		_pc_press(false)
	await _frames(2)


func _pc_drag(path: Array[Vector2]) -> void:
	_pc_point(path[0])
	_pc_press(true)
	for point: Vector2 in path.slice(1):
		for step: int in range(1, 5):
			_pc_point(_pc.os.cursor.lerp(point, float(step) / 4.0))
		await _frames(1)
	_pc_press(false)


## The average colour of the 3D view in a square of 2 × `half` px around where `world_point` is seen.
func _view_patch(world_point: Vector3, half: int) -> Color:
	await RenderingServer.frame_post_draw
	var image: Image = _world.get_texture().get_image()
	var center: Vector2i = Vector2i(_player.active_camera().unproject_position(world_point))
	var sum: Color = Color(0.0, 0.0, 0.0, 0.0)
	var count: int = 0
	for y: int in range(center.y - half, center.y + half, 4):
		for x: int in range(center.x - half, center.x + half, 4):
			if x >= 0 and y >= 0 and x < image.get_width() and y < image.get_height():
				sum += image.get_pixel(x, y)
				count += 1
	return sum / float(maxi(count, 1))


## The share of the pixels around `world_point` on screen (a square of 2 x `half`) that are lit (brightness over 0.2).
func _view_patch_lit(world_point: Vector3, half: int) -> float:
	await RenderingServer.frame_post_draw
	var image: Image = _world.get_texture().get_image()
	var center: Vector2i = Vector2i(_player.active_camera().unproject_position(world_point))
	var lit: int = 0
	var count: int = 0
	for y: int in range(center.y - half, center.y + half):
		for x: int in range(center.x - half, center.x + half):
			if x >= 0 and y >= 0 and x < image.get_width() and y < image.get_height():
				count += 1
				if image.get_pixel(x, y).get_luminance() > 0.2:
					lit += 1
	return float(lit) / float(maxi(count, 1))


static func _rgb(color: Color) -> Array[float]:
	return [snappedf(color.r, 0.01), snappedf(color.g, 0.01), snappedf(color.b, 0.01)]


func _wait_for(condition: Callable, seconds: float) -> bool:
	var waited: float = 0.0
	while not bool(condition.call()) and waited < seconds:
		await _seconds(0.1)
		waited += 0.1
	return bool(condition.call())


## Test: the arcade and the old PC, the vase's new place and the plant. The arcade: aimed at, stepped up to,
## a game started with Enter and played by the autopilot, lost by the rules (no more shooting, the frost
## costs the last flame), three letters typed, the score saved to the test's own file and read back, a new
## game paused by leaving. The PC: switched on at the tower (lights, the fill light, the BIOS, the logo,
## the desktop), used at the monitor through the pointer and the keys (a document in the notepad, typing,
## paint, the browser, a window dragged), the blue screen after the work and the restart by a key, then
## "Vypnout počítač". Screenshots s01..s13.
func _play_stations() -> Dictionary:
	var problems: PackedStringArray = PackedStringArray()
	var out: Dictionary = {}
	if _arcade == null or _pc == null:
		problems.append("the arcade or the PC is missing (arcade %s, PC %s)" % [_arcade != null, _pc != null])
		out["problems"] = problems
		return out

	# The arcade.
	await _stand_and_look(_arcade.screen_center(), _arcade.screen_normal(), 1.15)
	var offered: Dictionary[StringName, Dictionary] = _options(_player)
	if String(offered.get(VERB_INTERACT, {}).get("text", "")) != ARCADE_PLAY:
		problems.append("aiming at the arcade does not offer %s (%s)" % [ARCADE_PLAY, _prompt_text(offered)])
	await _shot("s01_arcade_attract", true)
	if not _act(_player, VERB_INTERACT) or _station != _arcade or not _player.is_focused():
		problems.append("E did not step up to the arcade")
	await _seconds(0.7)
	var screen: ArcadeScreen = _arcade.screen
	_station_key(_key_event(KEY_ENTER))
	_station_key(_key_event(KEY_ENTER, false))
	if screen.state != ArcadeScreen.State.PLAYING or screen.game == null:
		problems.append("Enter did not start a game at the arcade")
		out["problems"] = problems
		return out
	screen.autoplay = true
	await _seconds(8.0)
	await _shot("s02_arcade_playing", true)
	# The screen shows the game's night-blue picture (a broken screen material renders brown or black).
	var arcade_patch: Color = await _view_patch(_arcade.screen_center(), 80)
	out["arcade_screen_rgb"] = _rgb(arcade_patch)
	# The game draws bright ships and stars on a nearly black sky (`ArcadeScreen.COL_BG`), so the patch's mean is
	# close to black; a working screen has some lit pixels in it and is not brown.
	# Measured on three runs (2026-12-10): 0.0015 to 0.022 of a 280 px square, by what the game shows just then.
	var arcade_lit: float = await _view_patch_lit(_arcade.screen_center(), 140)
	out["arcade_screen_lit"] = snappedf(arcade_lit, 0.0001)
	if arcade_lit < 0.0003 or (arcade_patch.r > 0.1 and arcade_patch.r > arcade_patch.b + 0.05):
		problems.append("the arcade screen does not show the game (rgb %s, lit pixels %.4f)" % [_rgb(arcade_patch), arcade_lit])
	out["arcade_score_8s"] = screen.game.score
	out["arcade_wave_8s"] = screen.game.wave
	if screen.game.score <= 0:
		problems.append("the autopilot scored nothing in 8 s")
	screen.autoplay = false
	screen.game.flames = 1
	screen.game.frost = SparkGame.FROST_FULL - 1
	if not await _wait_for(func() -> bool: return screen.state != ArcadeScreen.State.PLAYING, 40.0):
		problems.append("the game did not end without shooting (40 s)")
	var final_score: int = screen.game.score
	out["arcade_final_score"] = final_score
	if not await _wait_for(func() -> bool: return screen.state == ArcadeScreen.State.NAME, ArcadeScreen.OVER_SEC + 1.0):
		problems.append("a first score did not ask for a name (state %d)" % screen.state)
	for letter: String in ["K", "L"]:
		_station_key(_letter_event(letter))
	await _shot("s03_arcade_name", true)
	_station_key(_letter_event("U"))
	await _seconds(0.4)
	await _shot("s04_arcade_table", true)
	if screen.state != ArcadeScreen.State.TABLE or screen.last_place != 0:
		problems.append("the typed name did not go into the table (state %d, place %d)" % [screen.state, screen.last_place])
	var saved: ArcadeScores = ArcadeScores.new(STATION_TEST_DIR.path_join("arcade.json"))
	saved.load_file()
	out["arcade_saved"] = saved.entries
	if saved.entries.size() != 1 or String(saved.entries[0]["name"]) != "KLU" or int(saved.entries[0]["score"]) != final_score:
		problems.append("the score file does not hold KLU %d (%s)" % [final_score, JSON.stringify(saved.entries)])
	for sound: StringName in [&"arcade_start", &"arcade_shot", &"arcade_over", &"arcade_record", &"arcade_saved"]:
		if int(_arcade.sounds_played.get(sound, 0)) == 0:
			problems.append("the arcade did not play %s" % sound)
	_station_key(_key_event(KEY_ENTER))
	await _seconds(0.5)
	_leave_station()
	await _seconds(0.6)
	if screen.state != ArcadeScreen.State.PAUSED or _player.is_focused() or _station != null:
		problems.append("leaving the arcade did not pause the game and give the view back (state %d)" % screen.state)

	# The PC: switched on at the tower.
	var normal: Vector3 = _pc.screen_normal()
	await _stand_and_look(_pc.button_position(), normal, 1.0)
	offered = _options(_player)
	if String(offered.get(VERB_INTERACT, {}).get("text", "")) != "Zapnout počítač":
		problems.append("aiming at the tower does not offer Zapnout počítač (%s)" % _prompt_text(offered))
	await _shot("s05_pc_tower", true)
	_act(_player, VERB_INTERACT)
	if not _pc.powered or not _room.is_fill_light_on(RetroPc.FILL_LIGHT_ID):
		problems.append("the PC did not switch on with its monitor light (on %s)" % _pc.powered)
	await _stand_and_look(_pc.screen_center(), normal, 1.1)
	await _seconds(1.4)
	await _shot("s06_pc_bios", true)
	offered = _options(_player)
	if String(offered.get(VERB_INTERACT, {}).get("text", "")) != "Pracovat na počítači":
		problems.append("aiming at the monitor does not offer Pracovat na počítači (%s)" % _prompt_text(offered))
	if not _act(_player, VERB_INTERACT) or _station != _pc:
		problems.append("E did not sit down at the PC")
	var os: WoknaOs = _pc.os
	if not await _wait_for(func() -> bool: return os.phase == WoknaOs.Phase.LOGO, WoknaOs.BIOS_SEC + 1.0):
		problems.append("the BIOS did not hand over to the logo")
	await _seconds(1.6)
	await _shot("s07_pc_logo")
	if not await _wait_for(func() -> bool: return os.is_desktop(), WoknaOs.LOGO_SEC + WoknaOs.WELCOME_SEC + 2.0):
		problems.append("Wokna did not reach the desktop (phase %d)" % os.phase)
	os.crash_after = 10000.0
	await _seconds(0.4)
	await _shot("s08_pc_desktop", true)
	var desktop_patch: Color = await _view_patch(_pc.screen_center(), 80)
	out["pc_desktop_rgb"] = _rgb(desktop_patch)
	if desktop_patch.b < desktop_patch.r + 0.1 or desktop_patch.get_luminance() < 0.15:
		problems.append("the PC's screen does not show the desktop's sky (rgb %s)" % [_rgb(desktop_patch)])

	# The PC: programs through the pointer and the keys.
	await _pc_double(os.icon_center("documents"))
	var documents: Dictionary = os.window_of("documents")
	if documents.is_empty():
		problems.append("a double click did not open Dokumenty")
	else:
		await _pc_double(os.item_center(documents, 0))
		if os.note_title != String(WoknaContent.DOCUMENTS[0]["name"]):
			problems.append("a double click on a document did not open it in the notepad (%s)" % os.note_title)
	for letter: String in "\nAhoj z testu":
		_pc.key(_key_event(KEY_ENTER) if letter == "\n" else _key_event(KEY_NONE, true, letter.unicode_at(0)))
	if not os.note_text.ends_with("\nAhoj z testu"):
		problems.append("the keys did not type into the notepad (%s)" % os.note_text.right(20))
	await _pc_click(os.start_button_center())
	await _pc_click(os.start_item_center("paint"))
	var paint: Dictionary = os.window_of("paint")
	if paint.is_empty():
		problems.append("the start menu did not open Malování")
	else:
		await _pc_click(os.paint_swatch_center(paint, 3))
		var canvas: Rect2 = os.paint_canvas(paint)
		var zigzag: Array[Vector2] = []
		for index: int in range(7):
			zigzag.append(canvas.position + Vector2(30.0 + 50.0 * index, 40.0 + 90.0 * float(index % 2)))
		await _pc_drag(zigzag)
		out["paint_strokes"] = os.strokes.size()
		if os.strokes.size() < 10:
			problems.append("dragging in Malování painted %d strokes" % os.strokes.size())
	await _pc_double(os.icon_center("internet"))
	await _seconds(WoknaOs.INTERNET_DIAL_SEC + 0.4)
	var internet: Dictionary = os.window_of("internet")
	if internet.is_empty() or not bool(internet["dialed"]):
		problems.append("the browser did not open and fail to connect")
	var notepad: Dictionary = os.window_of("notepad")
	if not notepad.is_empty():
		var before: Vector2 = (notepad["rect"] as Rect2).position
		await _pc_click(os.task_button_center(notepad))
		var move: Array[Vector2] = [os.title_center(notepad), os.title_center(notepad) + Vector2(-90.0, 150.0)]
		await _pc_drag(move)
		if ((notepad["rect"] as Rect2).position - before).length() < 100.0:
			problems.append("dragging the notepad's title bar did not move it")
	out["pc_windows"] = os.windows.size()
	await _seconds(0.3)
	await _shot("s09_pc_programs", true)

	# The PC: the blue screen after the work, any key restarts.
	os.crash_after = os.work_time + 1.5
	if not await _wait_for(func() -> bool: return os.phase == WoknaOs.Phase.BSOD, 4.0):
		problems.append("the work did not end in the blue screen")
	await _seconds(WoknaOs.BSOD_MIN_SEC + 0.4)
	await _shot("s10_pc_bsod", true)
	var bsod_patch: Color = await _view_patch(_pc.screen_center(), 80)
	out["pc_bsod_rgb"] = _rgb(bsod_patch)
	if bsod_patch.b < bsod_patch.r + 0.2:
		problems.append("the PC's screen is not blue on the blue screen (rgb %s)" % [_rgb(bsod_patch)])
	_pc.key(_key_event(KEY_SPACE, true, 32))
	if os.phase != WoknaOs.Phase.BIOS or not os.windows.is_empty():
		problems.append("a key on the blue screen did not restart the PC (phase %d)" % os.phase)
	if not await _wait_for(func() -> bool: return os.is_desktop(), WoknaOs.BIOS_SEC + WoknaOs.LOGO_SEC + WoknaOs.WELCOME_SEC + 2.0):
		problems.append("the restarted PC did not reach the desktop")
	os.crash_after = 10000.0
	await _pc_click(os.start_button_center())
	await _seconds(0.3)
	await _shot("s11_pc_start_menu", true)
	await _pc_click(os.shutdown_button_center())
	if not await _wait_for(func() -> bool: return not _pc.powered, WoknaOs.SHUTDOWN_SEC + 1.0):
		problems.append("Vypnout počítač did not switch the PC off")
	await _seconds(0.5)
	if _station != null or _player.is_focused() or _room.is_fill_light_on(RetroPc.FILL_LIGHT_ID):
		problems.append("after switching off the player still sits at the PC or its light is on")
	for sound: StringName in [&"pc_power", &"pc_hdd", &"pc_chime", &"pc_click", &"pc_error", &"pc_bsod", &"pc_off"]:
		if int(_pc.sounds_played.get(sound, 0)) == 0:
			problems.append("the PC did not play %s" % sound)
	out["pc_boots"] = os.boots
	out["pc_crashes"] = os.crashes
	out["static_memory_mb"] = snappedf(float(OS.get_static_memory_usage()) / 1048576.0, 0.1)

	# The vase on the side table by the couch, the plant in the corner.
	var side: Dictionary = _room.data.get("side_table", {})
	var plant: Dictionary = _room.data.get("plant", {})
	var vase_at: Vector3 = Vector3.INF
	for prop: Dictionary in _room.prop_definitions():
		if String(prop["id"]) == "vase":
			vase_at = ClubhouseRoom.transform_from(prop["transform"]).origin
	if side.is_empty() or plant.is_empty() or vase_at == Vector3.INF:
		problems.append("room.json lacks the side table, the plant or the vase")
	else:
		var top: Vector3 = ClubhouseRoom._vec(side["top"])
		out["vase_from_side_table_m"] = snappedf(Vector2(vase_at.x - top.x, vase_at.z - top.z).length(), 0.001)
		if Vector2(vase_at.x - top.x, vase_at.z - top.z).length() > 0.08 or absf(vase_at.y - top.y) > 0.03:
			problems.append("the vase does not stand on the side table (%s vs %s)" % [vase_at, top])
		var desk_monitor: Vector3 = _pc.screen_center()
		if Vector2(vase_at.x - desk_monitor.x, vase_at.z - desk_monitor.z).length() < 1.5:
			problems.append("the vase is still by the PC desk")
		await _stand_and_look(top + Vector3.UP * 0.15, Vector3(-1.0, 0.0, 0.25), 1.3)
		await _shot("s12_side_table")
		var pot: Vector3 = ClubhouseRoom._vec(plant["position"])
		await _stand_and_look(pot + Vector3.UP * 0.75, Vector3(-pot.x, 0.0, -pot.z), 2.0)
		await _shot("s13_plant")
	out["problems"] = problems
	return out


## Test (G3 slice B): the evening starts with the friends outside and the game shut. The friends write
## into the group thread, knock one by one, come in, greet by the warmth of the room (the stove is still
## cold), walk to the chairs they like and sit; then somebody says that everybody is here. Meanwhile the
## game cannot be opened, and the objective line names the first thing to do. The plan's times run
## EVENING_TEST_SPEED times faster; the walking is real.
func _test_arrival(out: Dictionary) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	if _evening == null or _friend_order.size() != 3:
		problems.append("the evening was not planned (%d friends)" % _friend_order.size())
		return problems
	var content: Dictionary = EveningPlan.read_file()
	var threads: MessageThreads = _phone.device.os.messages
	var group_before: int = threads.messages("parta").size()
	var inside_at_start: int = 0
	for participant: int in _friend_order:
		if _participants[participant].visible or not _state.seat_of(participant).is_empty():
			inside_at_start += 1
	if inside_at_start > 0:
		problems.append("%d friends are inside before anybody knocked" % inside_at_start)
	await _frames(2)
	var first_task: String = _evening.objective(false, false, false, false)
	out["objective_start"] = _objective.text if _objective.visible else ""
	if out["objective_start"] != first_task:
		problems.append("the objective at the start is '%s', not '%s'" % [out["objective_start"], first_task])
	# Stand where the door and the way to the table are in view.
	var door: Vector3 = _door_inside()
	var stand: Vector3 = Vector3(0.6, 0.0, 2.2)
	_player.place_at(stand, door - stand)
	_player.look_at_point(door.lerp(_room.table_center(), 0.35) + Vector3.UP * 0.9)
	var gate_tries: int = 0
	var gate_refused: int = 0
	var coming_in_shot: bool = false
	var greeting_shown: String = ""
	var started_msec: int = Time.get_ticks_msec()
	var waited: float = 0.0
	while waited < 45.0:
		await get_tree().process_frame
		waited = (Time.get_ticks_msec() - started_msec) / 1000.0
		if gate_tries == 0 and _evening.knocks() >= 1 and not _all_friends_seated():
			gate_tries += 1
			if not _on_open_requested() and _notice == NOT_SEATED_NOTICE and _card_rules == null:
				gate_refused += 1
			_notice_left = 0.0
		if not coming_in_shot:
			for participant: int in _walks:
				if _walks[participant].seconds > 0.6:
					coming_in_shot = true
					await _shot("00a_friend_comes_in", true)
					if _subtitle.visible:
						greeting_shown = "%s %s" % [(_subtitle.get_child(0) as Label).text, (_subtitle.get_child(1) as Label).text]
					break
		if _outside.is_empty() and _entries.is_empty() and _walks.is_empty() and _all_friends_seated() \
				and not String(_arrival_log["all_seated_line"]).is_empty() and _room.get_door_open() == 0.0:
			break
	out["seconds"] = snappedf(waited, 0.1)
	out["knock_s"] = _arrival_log["knock_s"]
	out["walk_s"] = (_arrival_log["walk_s"] as Dictionary).values()
	out["rescues"] = _arrival_log["rescues"]
	out["greetings"] = _arrival_log["greetings"]
	out["all_seated_line"] = _arrival_log["all_seated_line"]
	out["gate_refused"] = "%d of %d" % [gate_refused, gate_tries]
	var knocks: Array = _arrival_log["knock_s"]
	if knocks.size() != _friend_order.size():
		problems.append("%d knocks (%d expected)" % [knocks.size(), _friend_order.size()])
	for index: int in range(1, knocks.size()):
		if float(knocks[index]) <= float(knocks[index - 1]):
			problems.append("knock %d did not come after knock %d" % [index, index - 1])
	var seated_names: PackedStringArray = PackedStringArray()
	for index: int in range(_friend_order.size()):
		var participant: int = _friend_order[index]
		var friend: PlayerController = _participants[participant]
		var seat_id: String = _state.seat_of(participant)
		var walked: float = float((_arrival_log["walk_s"] as Dictionary).get(participant, -1.0))
		if seat_id.is_empty() or friend.mode != PlayerController.Mode.SEATED:
			problems.append("friend %d does not sit %.0f s after the start" % [index, waited])
			continue
		seated_names.append("%s %s" % [friend.appearance.display_name, seat_id])
		if seat_id != _seat_wish[participant]:
			problems.append("friend %d sits on %s, not on the chair it likes (%s)" % [index, seat_id, _seat_wish[participant]])
		if friend.global_position.distance_to(_room.seat_transform(seat_id).origin) > 0.1:
			problems.append("friend %d is not on its chair (%.2f m off)" % [index, friend.global_position.distance_to(_room.seat_transform(seat_id).origin)])
		if walked < 0.0 or walked > 15.0:
			problems.append("friend %d walked %.1f s to its chair (at most 15)" % [index, walked])
	out["seats"] = seated_names
	if int(_arrival_log["rescues"]) != 0:
		problems.append("friends got stuck on the way and were put on their path %d times" % int(_arrival_log["rescues"]))
	var cold: Array = content.get("greet_cold", [])
	var greetings: Array = _arrival_log["greetings"]
	if greetings.size() != _friend_order.size():
		problems.append("%d greetings (%d expected)" % [greetings.size(), _friend_order.size()])
	for greeting: Variant in greetings:
		if not cold.has(greeting):
			problems.append("'%s' is not a greeting for a cold room" % greeting)
	var first_friend: PlayerController = _participants[_friend_order[0]]
	var greeting_expected: String = "%s: %s" % [first_friend.appearance.display_name, greetings[0] if not greetings.is_empty() else ""]
	out["greeting_shown"] = greeting_shown
	if greeting_shown != greeting_expected:
		problems.append("the subtitle showed '%s' while the first friend came in, not '%s'" % [greeting_shown, greeting_expected])
	if String(_arrival_log["all_seated_line"]).is_empty():
		problems.append("nobody said that everybody is here")
	if gate_tries != 1 or gate_refused != gate_tries:
		problems.append("the game could be opened while friends were missing (refused %d of %d)" % [gate_refused, gate_tries])
	var added: Array = threads.messages("parta").slice(group_before)
	var expected: Array = content.get("messages", [])
	out["messages"] = added.size()
	if added.size() != expected.size():
		problems.append("%d new messages in the group thread (%d expected)" % [added.size(), expected.size()])
	else:
		for index: int in range(added.size()):
			var got: Dictionary = added[index]
			var want: Dictionary = expected[index]
			if String(got["from"]) != String(want["from"]) or String(got["text"]) != String(want["text"]):
				problems.append("message %d is '%s: %s', not '%s: %s'" % [index, got["from"], got["text"], want["from"], want["text"]])
	# The door opened all the way for the friends and is shut again; every friend stepped in from the porch.
	var open_deg: float = float(_room.data.get("door", {}).get("open_deg", 90.0))
	var came_from: Array = _arrival_log["came_from_m"]
	out["door"] = {"opens": _arrival_log["door_opens"], "shuts": _arrival_log["door_shuts"], "most": snappedf(float(_arrival_log["door_most"]), 0.01),
			"leaf_most_deg": snappedf(float(_arrival_log["leaf_most_deg"]), 0.1), "end": snappedf(_room.get_door_open(), 0.01),
			"leaf_end_deg": snappedf(_room.door_leaf_angle_deg(), 0.1)}
	out["came_from_m"] = came_from
	if int(_arrival_log["door_opens"]) != _friend_order.size() or int(_arrival_log["door_shuts"]) != _friend_order.size():
		problems.append("the door opened %d times and shut %d times (once each for each of %d friends)" % [int(_arrival_log["door_opens"]), int(_arrival_log["door_shuts"]), _friend_order.size()])
	if float(_arrival_log["door_most"]) < 0.99 or float(_arrival_log["leaf_most_deg"]) < open_deg - 1.0:
		problems.append("the door opened only %.2f of the way, its leaf turned %.1f° (%.0f° expected)" % [float(_arrival_log["door_most"]), float(_arrival_log["leaf_most_deg"]), open_deg])
	if _room.get_door_open() > 0.0 or _room.door_leaf_angle_deg() > 0.5:
		problems.append("the door is not shut at the end (%.2f, leaf %.1f°)" % [_room.get_door_open(), _room.door_leaf_angle_deg()])
	if came_from.size() != _friend_order.size():
		problems.append("%d friends stepped in from the porch (%d expected)" % [came_from.size(), _friend_order.size()])
	for index: int in range(came_from.size()):
		if float(came_from[index]) < FriendWalk.PORCH_WAIT - 0.1:
			problems.append("friend %d stepped in %.2f m outside the wall, not from the porch" % [index, float(came_from[index])])
	var door_at_entry: Array = _arrival_log["door_at_entry"]
	out["door_at_entry"] = door_at_entry
	for index: int in range(door_at_entry.size()):
		if float(door_at_entry[index]) < ENTER_AT_OPEN - 0.01:
			problems.append("the door was only %.2f open when friend %d stepped in" % [float(door_at_entry[index]), index])
	# Open the door and look out: the porch, the snow and the night. Then walk at it: the doorway stops
	# the player, the open door too.
	var inside: Vector3 = _room.door_inside(1.7)
	_player.place_at(inside, _room.door_outside(1.0) - inside)
	_player.look_at_point(_room.door_outside(2.5) + Vector3.UP * 1.1)
	await _physics_frames(4)
	await _shot("00c_door_shut", true)
	_room.set_door_open(1.0)
	await _physics_frames(4)
	await _shot("00d_door_open", true)
	_player.set_move(Vector2(0.0, 1.0))
	await _seconds(2.0)
	_player.set_move(Vector2.ZERO)
	var outward: Vector3 = _room.door_outside(1.0) - _room.door_outside(0.0)
	var past_wall: float = (_player.global_position - _room.door_outside(0.0)).dot(outward)
	out["walk_out_past_wall_m"] = snappedf(past_wall, 0.01)
	if past_wall > 0.03 - PlayerController.BODY_RADIUS:
		problems.append("the player walked out through the open door (%.2f m past the wall)" % past_wall)
	_room.set_door_open(0.0)
	# In third person with the back to the shut door, the camera stays in the room: the doorway stops the
	# camera arm (it starts at the right shoulder, so the player stands that far left of the door's middle).
	# With a camera on it the arm puts the camera at the contact itself (no margin): at the wall plane.
	var inward: Vector3 = -outward
	_player.place_at(_room.door_inside(0.32) - inward.cross(Vector3.UP).normalized() * 0.48, inward)
	_player.set_first_person(false)
	await _physics_frames(8)
	var camera_past_wall: float = (_player.active_camera().global_position - _room.door_outside(0.0)).dot(outward)
	out["third_person_camera_past_wall_m"] = snappedf(camera_past_wall, 0.001)
	if camera_past_wall > 0.02:
		problems.append("the third-person camera went out through the shut door (%.2f m past the wall)" % camera_past_wall)
	await _shot("00e_third_person_at_door", true)
	_player.set_first_person(true)
	var spawn_at: Transform3D = _room.spawn_transform()
	_player.place_at(spawn_at.origin, spawn_at.basis.z)
	_player.look_at_point(_room.table_center() + Vector3.UP * 0.25)
	await _physics_frames(4)
	await _shot("00b_friends_seated", true)
	out["objective_end"] = _objective.text if _objective.visible else ""
	if out["objective_end"] != first_task:
		problems.append("with the stove still cold the objective is '%s', not '%s'" % [out["objective_end"], first_task])
	return problems


## --phone-test: only the phone part of the autotest.
func _run_phone_test() -> void:
	DirAccess.make_dir_recursive_absolute(_autotest_dir)
	await _seconds(1.0)
	var played: Dictionary = await _play_phone()
	var problems: PackedStringArray = played["problems"]
	played.erase("problems")
	print("PHONE_REPORT %s" % JSON.stringify(played))
	print("PHONE_OK" if problems.is_empty() else "PHONE_FAIL %s" % "; ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)


## Test: the phone from the pocket into the hand and back, every app used through its screen the way
## the mouse uses it (a point of the view, a ray onto the glass, a pixel of the screen).
func _play_phone() -> Dictionary:
	var problems: PackedStringArray = PackedStringArray()
	var out: Dictionary = {}
	var spawn: Transform3D = _room.spawn_transform()
	_player.set_first_person(true)
	_player.place_at(spawn.origin + spawn.basis.z * 0.6, spawn.basis.z)
	await _physics_frames(6)
	var device: PhoneDevice = _phone.device
	var phone_os: PhoneOS = device.os
	if _phone.is_up() or device.visible:
		problems.append("the phone is out before Tab")

	# Out of the pocket into the hand, the view on the screen.
	_phone_up()
	await _seconds(PhoneCarry.RAISE_SEC + 0.4)
	var hold: CharacterPhoneHold = _player.rig.phone_hold()
	if not _phone.is_ready() or not _player.is_focused() or not device.visible or not phone_os.awake:
		problems.append("Tab did not bring the phone up")
	if hold == null or hold.card != device or hold.weight < 0.99 or hold.attach > 0.01:
		problems.append("the phone is not in the hand")
	var gap: float = await _phone_hand_gap()
	out["hand_gap_m"] = snappedf(gap, 0.001)
	out["phone_fov"] = snappedf(_phone.fov(), 0.1)
	out["phone_distance_m"] = snappedf(_player.eye_position().distance_to(device.screen_center()), 0.001)
	out["arm_length_m"] = snappedf(hold.arm_length(), 0.001) if hold != null else 0.0
	if gap > 0.02:
		problems.append("the hand is %.3f m from the phone" % gap)
	problems.append_array(_phone_view_problems("first_person", out))
	var mapping: float = 0.0
	for pixel: Vector2 in [Vector2(20.0, 30.0), PhoneUi.SCREEN * 0.5, PhoneUi.SCREEN - Vector2(15.0, 40.0), phone_os.icon_center(&"snake")]:
		mapping = maxf(mapping, _phone.pixel_at(_phone_view_point(pixel)).distance_to(pixel))
	out["pixel_mapping_error_px"] = snappedf(mapping, 0.01)
	if mapping > 1.0:
		problems.append("a point of the view lands %.2f px off on the screen" % mapping)
	if _phone.pixel_at(Vector2(5.0, 5.0)).x >= 0.0:
		problems.append("the corner of the view counts as the phone screen")
	problems.append_array(await _phone_screen_light(out))
	await _shot("p01_phone_home", true)

	# Snake: opened by a click on its icon, started by a click on an arrow, then steered with the keys.
	if not await _phone_click(phone_os.icon_center(&"snake")) or phone_os.current_app() != &"snake":
		problems.append("a click on the snake icon did not open the game")
	var snake: SnakeApp = phone_os.app(&"snake") as SnakeApp
	snake.restart(5)
	await _phone_click(snake.arrow_center(SnakeGame.UP))
	if not snake.playing:
		problems.append("a click on an arrow did not start the snake")
	var keys: Dictionary[Vector2i, Key] = {SnakeGame.UP: KEY_UP, SnakeGame.DOWN: KEY_DOWN, SnakeGame.LEFT: KEY_LEFT, SnakeGame.RIGHT: KEY_RIGHT}
	var best_score: int = 0
	var games: int = 1
	var snake_shot: bool = false
	var until: int = Time.get_ticks_msec() + 9000
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
		var game: SnakeGame = snake.game
		best_score = maxi(best_score, game.score)
		if not game.alive:
			games += 1
			snake.restart(5 + games)
			_phone.key(KEY_UP)
			continue
		if not snake_shot and game.score >= 2:
			snake_shot = true
			await _shot("p02_snake")
		var head: Vector2i = game.body[0]
		var way: Vector2i = SnakeGame.UP
		if game.food.x != head.x:
			way = SnakeGame.RIGHT if game.food.x > head.x else SnakeGame.LEFT
		elif game.food.y > head.y:
			way = SnakeGame.DOWN
		if way == -game.direction:
			if way.y == 0:
				way = SnakeGame.DOWN if head.y * 2 < game.height else SnakeGame.UP
			else:
				way = SnakeGame.RIGHT if head.x * 2 < game.width else SnakeGame.LEFT
		_phone.key(keys[way])
	out["snake_best_score"] = best_score
	out["snake_games"] = games
	if best_score < 2:
		problems.append("the steered snake ate only %d" % best_score)
	if int(device.sounds_played.get(&"snake_eat", 0)) < best_score:
		problems.append("the snake ate without a sound")
	if not snake_shot:
		await _shot("p02_snake")
	if not _phone.key(KEY_BACKSPACE) or phone_os.current_app() != &"":
		problems.append("Backspace did not lead back to the home screen")

	# Messages: the group thread opened by a click, a reply picked by a click, the friends answer.
	await _phone_click(phone_os.icon_center(&"messages"))
	var chat: MessagesApp = phone_os.app(&"messages") as MessagesApp
	if phone_os.current_app() != &"messages":
		problems.append("a click on the messages icon did not open them")
	var unread_before: int = phone_os.messages.unread_total()
	await _phone_click(chat.row_center("parta"))
	if chat.shown_thread() != "parta":
		problems.append("a click on the group did not open its thread")
	if phone_os.messages.unread_total() >= unread_before:
		problems.append("opening the group did not mark it read")
	var before: int = phone_os.messages.messages("parta").size()
	var replies: Array[Vector2] = chat.choice_centers()
	if replies.is_empty():
		problems.append("the group thread offers no reply")
	else:
		await _phone_click(replies[0])
		for _wait: int in range(60):
			if phone_os.messages.messages("parta").size() >= before + 2:
				break
			await _seconds(0.1)
	var added: int = phone_os.messages.messages("parta").size() - before
	out["group_messages_added"] = added
	if added < 2:
		problems.append("a picked reply got no answer (%d new messages)" % added)
	await _seconds(0.3)
	await _shot("p03_messages")

	# A message that comes while the phone is in the pocket: a ding and a notice in the prompt.
	_phone.key(KEY_BACKSPACE)
	await _phone_click(chat.row_center("friend_a"))
	var dings: int = int(device.sounds_played.get(&"phone_ding", 0))
	var replies_a: Array[Vector2] = chat.choice_centers()
	if replies_a.is_empty():
		problems.append("the thread of a friend offers no reply")
	else:
		await _phone_click(replies_a[0])
		_phone_down()
		for _wait: int in range(80):
			if _notice_left > 0.0:
				break
			await _seconds(0.1)
	if _notice_left <= 0.0 or not _notice.begins_with("Nová zpráva"):
		problems.append("a message in the pocket showed no notice")
	if int(device.sounds_played.get(&"phone_ding", 0)) <= dings:
		problems.append("a message in the pocket made no sound")
	await _shot("p04_notice", true)
	_phone_up()
	await _seconds(PhoneCarry.RAISE_SEC + 0.3)

	# Camera: home by the home bar, a photo of the room, saved as a picture.
	await _phone_click(phone_os.home_bar_center())
	if phone_os.current_app() != &"":
		problems.append("a click on the home bar did not lead home")
	await _phone_click(phone_os.icon_center(&"camera"))
	var camera_app: CameraApp = phone_os.app(&"camera") as CameraApp
	await _seconds(PhoneCarry.AIM_SEC + 0.3)
	var finder: float = _image_spread(camera_app.finder_image())
	out["finder_spread"] = snappedf(finder, 0.001)
	if phone_os.current_app() != &"camera" or finder < 0.02:
		problems.append("the camera shows no picture of the room")
	var aimed: Dictionary = await _camera_mode(camera_app, out)
	problems.append_array(aimed["problems"])
	var photo: Image = Image.load_from_file(camera_app.last_photo) if not camera_app.last_photo.is_empty() else null
	if photo == null or not camera_app.last_photo.begins_with(phone_os.photos_dir()):
		problems.append("the shutter saved no photo")
	else:
		out["photo_size"] = [photo.get_width(), photo.get_height()]
		out["photo_spread"] = snappedf(_image_spread(photo), 0.001)
		if _image_spread(photo) < 0.02:
			problems.append("the photo is one flat colour")

	# Gallery: the photos are there, the newest opens big, and from there it goes to the friend who
	# asked for it; the friend answers by what it shows.
	await _phone_click(phone_os.icon_center(&"gallery"))
	var gallery: GalleryApp = phone_os.app(&"gallery") as GalleryApp
	out["gallery_photos"] = gallery.photo_count()
	if phone_os.current_app() != &"gallery" or gallery.photo_count() != int(aimed["photos"]):
		problems.append("the gallery shows %d photos, not the %d taken" % [gallery.photo_count(), int(aimed["photos"])])
	await _shot("p06_gallery")
	await _phone_click(gallery.first_tile_center())
	if not gallery.showing_photo():
		problems.append("a click on a photo did not open it")
	await _shot("p07_photo")
	await _phone_click(gallery.send_center())
	if not await _phone_click(gallery.send_row_center("friend_a")):
		problems.append("the photo could not be sent to the friend who asked for it")
	var friend_thread: Array = phone_os.messages.messages("friend_a")
	var sent_photo: Dictionary = friend_thread.back() if not friend_thread.is_empty() else {}
	if phone_os.current_app() != &"messages" or chat.shown_thread() != "friend_a" or String(sent_photo.get("photo", "")) != camera_app.last_photo:
		problems.append("the sent photo is not the last message of the friend's thread")
	var thanks: String = ""
	for _wait: int in range(80):
		var last: Dictionary = phone_os.messages.messages("friend_a").back()
		if not bool(last["mine"]):
			thanks = String(last["text"])
			break
		await _seconds(0.1)
	out["photo_answer"] = thanks
	if thanks != phone_os.messages.fill("Paráda, i s kamny! Hned to visí na nástěnce."):
		problems.append("the friend did not answer the photo with the stove ('%s')" % thanks)
	await _seconds(0.3)
	await _shot("p07b_photo_sent")
	_phone.key(KEY_BACKSPACE)
	_phone.key(KEY_BACKSPACE)

	# BrainRot TV: a clip plays, the wheel goes to the next one, a click on the heart likes it.
	await _phone_click(phone_os.icon_center(&"brainrot"))
	var tv: BrainrotApp = phone_os.app(&"brainrot") as BrainrotApp
	await _seconds(1.2)
	var first_clip: String = String(tv.feed.current().get("path", ""))
	if phone_os.current_app() != &"brainrot" or not tv.is_playing() or tv.stream_position() < 0.3:
		problems.append("the first clip does not play")
	var frame: Texture2D = tv.video_texture()
	var clip_spread: float = _image_spread(frame.get_image() if frame != null else null)
	out["clip_spread"] = snappedf(clip_spread, 0.001)
	if clip_spread < 0.02:
		problems.append("the clip shows no picture")
	await _shot("p08_brainrot")
	var started: int = tv.clips_started
	await _phone_wheel(PhoneUi.SCREEN * 0.5, false)
	await _seconds(0.6)
	if tv.clips_started <= started or String(tv.feed.current().get("path", "")) == first_clip or not tv.is_playing():
		problems.append("the wheel did not go to the next clip")
	await _phone_click(tv.heart_center())
	if not bool(tv.feed.current().get("liked", false)):
		problems.append("a click on the heart did not like the clip")
	await _shot("p09_brainrot_next")

	# Away with Tab: the view comes back to the eyes, the hand lets go, the phone sleeps.
	_phone_down()
	await _seconds(PhoneCarry.LOWER_SEC + 0.4)
	if _phone.is_up() or _player.is_focused() or device.visible or phone_os.awake or tv.is_playing():
		problems.append("the phone did not go away")
	if hold != null and (hold.card != null or hold.weight > 0.0):
		problems.append("the hand still holds the phone")
	if _player.active_camera().name != &"FirstPerson":
		problems.append("the view did not come back to the eyes")
	await _shot("p10_phone_away", true)

	# From the third person view: the same view on the phone, then back to the third person.
	_player.set_first_person(false)
	await _physics_frames(4)
	_phone_up()
	await _seconds(PhoneCarry.RAISE_SEC + 0.4)
	problems.append_array(_phone_view_problems("third_person", out))
	await _shot("p11_phone_third_person")
	_phone_down()
	await _seconds(PhoneCarry.LOWER_SEC + 0.4)
	if _player.active_camera().name != &"ThirdPerson":
		problems.append("the view did not come back to the third person")
	_player.set_first_person(true)
	out["sounds"] = device.sounds_played.duplicate()
	out["problems"] = problems
	return out


## Test helper: the point of the 3D view where a screen pixel of the phone is.
func _phone_view_point(pixel: Vector2) -> Vector2:
	return _player.active_camera().unproject_position(_phone.device.world_of(pixel))


## Test helper: a click on the phone the way the mouse makes it (moved there, pressed, released), through
## `PhoneCarry.mouse`. True when every event landed on the screen.
func _phone_click(pixel: Vector2) -> bool:
	var point: Vector2 = _phone_view_point(pixel)
	var landed: bool = _phone.mouse(InputEventMouseMotion.new(), point)
	for pressed: bool in [true, false]:
		var click: InputEventMouseButton = InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		landed = _phone.mouse(click, point) and landed
	await _frames(2)
	return landed


## Test helper: one notch of the mouse wheel over a screen pixel of the phone.
func _phone_wheel(pixel: Vector2, up: bool) -> void:
	var point: Vector2 = _phone_view_point(pixel)
	for pressed: bool in [true, false]:
		var turn: InputEventMouseButton = InputEventMouseButton.new()
		turn.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
		turn.pressed = pressed
		turn.factor = 1.0
		_phone.mouse(turn, point)
	await _frames(2)


## Test helper: the phone's screen in the 3D view is whole, faces the eyes and takes 60 to 95 % of the height.
func _phone_view_problems(tag: String, out: Dictionary) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var camera: Camera3D = _player.active_camera()
	var view: Rect2 = Rect2(Vector2.ZERO, Vector2(_world.size))
	var top: float = INF
	var bottom: float = -INF
	for corner: Vector2 in [Vector2.ZERO, Vector2(PhoneUi.SCREEN.x, 0.0), PhoneUi.SCREEN, Vector2(0.0, PhoneUi.SCREEN.y)]:
		var spot: Vector3 = _phone.device.world_of(corner)
		var point: Vector2 = camera.unproject_position(spot)
		if camera.is_position_behind(spot) or not view.has_point(point):
			problems.append("%s: a corner of the phone screen is outside the view" % tag)
			break
		top = minf(top, point.y)
		bottom = maxf(bottom, point.y)
	var share: float = (bottom - top) / view.size.y
	out["%s_screen_height" % tag] = snappedf(share, 0.01)
	if share < 0.6 or share > 0.95:
		problems.append("%s: the phone screen takes %.2f of the view height (0.60 to 0.95)" % [tag, share])
	var facing: float = camera.global_basis.z.dot(_phone.device.global_basis.z)
	out["%s_screen_facing" % tag] = snappedf(facing, 0.001)
	if facing < 0.95:
		problems.append("%s: the screen does not face the eyes (%.3f)" % [tag, facing])
	return problems


## Test (F1 of the v10 play test, "telefon přesvícený"): how the phone screen comes out in the view. A
## pattern laid over the screen shows patches of white, the page colour, mid grey and three colours of the
## phone's look, read back from the rendered view; then the whole screen white and the whole screen
## black, with the phone's frame just above the glass read both times (a glow of the screen lights it up).
func _phone_screen_light(out: Dictionary) -> PackedStringArray:
	const WHITE_MOST: float = 0.88          # white reads below this: not burnt out
	const WHITE_LEAST: float = 0.72         # and above this: still the brightest thing in the hand
	const GREY_OFF_MOST: float = 0.05       # mid grey (0.5) comes out as drawn, within this
	const SPILL_MOST: float = 0.02          # how much a white screen may light up the frame above the glass
	const HUE_MOST: float = 0.04            # a colour keeps its hue within this share of a full turn
	const SATURATION_LEAST: float = 0.75    # and this share of its saturation
	var problems: PackedStringArray = PackedStringArray()
	var device: PhoneDevice = _phone.device
	var camera: Camera3D = _player.active_camera()
	var patches: Array[Color] = [Color.WHITE, PhoneUi.COL_PAGE, Color(0.5, 0.5, 0.5), PhoneUi.COL_BUBBLE_MINE,
			PhoneUi.AVATAR_COLORS[0], PhoneUi.AVATAR_COLORS[1]]
	var centers: Array[Vector2] = [Vector2(117.0, 198.0), Vector2(315.0, 198.0), Vector2(117.0, 450.0),
			Vector2(315.0, 450.0), Vector2(117.0, 702.0), Vector2(315.0, 702.0)]
	var fill: Array[Color] = []             # empty: the patches on black; one colour: the whole screen in it
	var layer: CanvasLayer = CanvasLayer.new()
	layer.name = "LightTest"
	layer.layer = 100
	var pattern: Control = Control.new()
	pattern.size = PhoneUi.SCREEN
	pattern.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pattern.draw.connect(func() -> void:
		pattern.draw_rect(Rect2(Vector2.ZERO, PhoneUi.SCREEN), Color.BLACK if fill.is_empty() else fill[0])
		if fill.is_empty():
			for index: int in range(patches.size()):
				pattern.draw_rect(Rect2(centers[index] - Vector2(80.0, 80.0), Vector2(160.0, 160.0)), patches[index]))
	layer.add_child(pattern)
	device.screen_viewport.add_child(layer)
	var frame: Array[Vector2] = []
	for along: float in [0.3, 0.5, 0.7]:
		frame.append(camera.unproject_position(device.world_of(Vector2(PhoneUi.SCREEN.x * along, -14.0))))

	var shown: Image = await _world_picture()
	var seen: Array[Color] = []
	for center: Vector2 in centers:
		seen.append(_mean_color(shown, camera.unproject_position(device.world_of(center))))
	fill.assign([Color.WHITE])
	pattern.queue_redraw()
	var lit: Image = await _world_picture()
	fill.assign([Color.BLACK])
	pattern.queue_redraw()
	var dark: Image = await _world_picture()
	var spill: float = 0.0
	for point: Vector2 in frame:
		spill = maxf(spill, _luma(_mean_color(lit, point)) - _luma(_mean_color(dark, point)))
	layer.queue_free()

	var white: float = maxf(seen[0].r, maxf(seen[0].g, seen[0].b))
	var grey: float = (seen[2].r + seen[2].g + seen[2].b) / 3.0
	out["screen_white"] = snappedf(white, 0.001)
	out["screen_page"] = snappedf(maxf(seen[1].r, maxf(seen[1].g, seen[1].b)), 0.001)
	out["screen_grey"] = snappedf(grey, 0.001)
	out["screen_spill"] = snappedf(spill, 0.001)
	if white > WHITE_MOST or white < WHITE_LEAST:
		problems.append("the phone's white reads %.3f in the view (%.2f to %.2f)" % [white, WHITE_LEAST, WHITE_MOST])
	if absf(grey - 0.5) > GREY_OFF_MOST:
		problems.append("the phone's mid grey (0.5) reads %.3f in the view" % grey)
	if spill > SPILL_MOST:
		problems.append("a white phone screen lights up its frame by %.3f (a glow; at most %.2f)" % [spill, SPILL_MOST])
	var kept: Array[String] = []
	for index: int in range(3, patches.size()):
		var source: Color = patches[index]
		var turn: float = absf(seen[index].h - source.h)
		turn = minf(turn, 1.0 - turn)
		var share: float = seen[index].s / maxf(source.s, 0.001)
		kept.append("%.0f deg %.2f" % [turn * 360.0, share])
		if turn > HUE_MOST or share < SATURATION_LEAST:
			problems.append("a colour of the phone comes out %.0f degrees off with %.2f of its saturation" % [turn * 360.0, share])
	out["screen_colors"] = kept
	return problems


## Test helper: the next picture of the world view, once it is drawn.
func _world_picture() -> Image:
	await _frames(3)
	await RenderingServer.frame_post_draw
	return _world.get_texture().get_image()


## Test helper: the mean colour of a small square of a picture around a point.
static func _mean_color(image: Image, point: Vector2, radius: int = 2) -> Color:
	var sum: Color = Color(0.0, 0.0, 0.0, 0.0)
	var count: int = 0
	var middle: Vector2i = Vector2i(point.round())
	for dy: int in range(-radius, radius + 1):
		for dx: int in range(-radius, radius + 1):
			var at: Vector2i = middle + Vector2i(dx, dy)
			if at.x >= 0 and at.y >= 0 and at.x < image.get_width() and at.y < image.get_height():
				var pixel: Color = image.get_pixelv(at)
				sum += Color(pixel.r, pixel.g, pixel.b, 1.0)
				count += 1
	return sum / float(maxi(count, 1))


## Test helper: the brightness of a picture colour (Rec. 709 weights on the stored values).
static func _luma(color: Color) -> float:
	return 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b

## Test (F3 of the v10 play test): Foťák opened by its icon is a camera mode: the view goes back to the
## eyes, the phone stays in the hand before them with its lens where they look, the player may walk,
## the left button takes a photo with the names of what it shows, the wheel zooms, the right button goes
## back to the phone. A photo of a friend (when one is in the room), one away from the stove and one of
## the stove (the newest); the player ends where they started. Returns the problems and the photos taken.
func _camera_mode(camera_app: CameraApp, out: Dictionary) -> Dictionary:
	var problems: PackedStringArray = PackedStringArray()
	var device: PhoneDevice = _phone.device
	var hold: CharacterPhoneHold = _player.rig.phone_hold()
	var start: Transform3D = _player.global_transform
	var shutters: int = int(device.sounds_played.get(&"phone_shutter", 0))
	var photos: int = 0
	if not _phone.is_aiming() or _player.is_focused() or _player.active_camera().name != &"FirstPerson":
		problems.append("Foťák did not start the camera mode (aiming %s, focused %s, camera %s)" % [_phone.is_aiming(), _player.is_focused(), _player.active_camera().name])
	if not _can_walk():
		problems.append("the player cannot walk in the camera mode")
	await _frames(2)
	if _prompt.text != AIM_PROMPT:
		problems.append("the prompt in the camera mode is '%s'" % _prompt.text)
	var gap: float = await _phone_hand_gap()
	var lens_on_view: float = (-device.lens.global_basis.z).dot(_player.view_direction())
	out["aim_hand_gap_m"] = snappedf(gap, 0.001)
	out["aim_lens_on_view"] = snappedf(lens_on_view, 0.001)
	if hold == null or hold.weight < 0.99 or gap > 0.02:
		problems.append("in the camera mode the phone is not in the hand (%.3f m)" % gap)
	if lens_on_view < 0.98:
		problems.append("in the camera mode the lens does not look where the eyes look (%.3f)" % lens_on_view)
	var click: InputEventMouseButton = InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	# A friend in the room: the photo names them by their role.
	var friend_spot: Node3D = device.os.photo_subjects.get("a", null)
	var friend_in: bool = friend_spot != null and not _outside.has(LOCAL_PARTICIPANT + 1)
	if friend_in:
		_player.look_at_point(friend_spot.global_position)
		await _frames(4)
		_aim_phone(click, true)
		photos += 1
		out["aim_friend_subjects"] = Array(camera_app.last_subjects)
		if not camera_app.last_subjects.has("a"):
			problems.append("a photo of the friend does not name them (%s)" % camera_app.last_subjects)
	else:
		out["aim_friend_subjects"] = "no friend in the room"
	# Walking with the phone up.
	var from: Vector3 = _player.global_position
	_player.set_move(Vector2(0.0, 1.0))
	await _seconds(0.6)
	_player.set_move(Vector2.ZERO)
	var walked: float = Vector2(_player.global_position.x - from.x, _player.global_position.z - from.z).length()
	out["aim_walked_m"] = snappedf(walked, 0.01)
	if walked < 0.3 or not _phone.is_aiming():
		problems.append("the player did not walk in the camera mode (%.2f m)" % walked)
	# Zoom by the wheel.
	var wheel: InputEventMouseButton = InputEventMouseButton.new()
	wheel.pressed = true
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	_aim_phone(wheel, true)
	_aim_phone(wheel, true)
	out["aim_zoom"] = snappedf(camera_app.zoom, 0.01)
	if absf(camera_app.zoom - CameraApp.ZOOM_STEP * CameraApp.ZOOM_STEP) > 0.01:
		problems.append("two steps of the wheel zoomed to %.2f" % camera_app.zoom)
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	_aim_phone(wheel, true)
	_aim_phone(wheel, true)
	# A photo away from the stove, then one of it.
	var stove: Node3D = device.os.photo_subjects.get("stove", null)
	if stove == null:
		problems.append("the stove is not something a photo can show")
	else:
		var front: Vector3 = ClubhouseRoom._vec((_room.data["stove"] as Dictionary)["front"])
		await _stand_and_look(stove.global_position, front, 1.8)
		_player.add_look(PI, 0.0)
		await _frames(4)
		_aim_phone(click, true)
		photos += 1
		var away: PackedStringArray = camera_app.last_subjects
		await _stand_and_look(stove.global_position, front, 1.8)
		await _frames(4)
		await _shot("p05_camera_mode", true)
		_aim_phone(click, true)
		photos += 1
		out["aim_subjects"] = [Array(away), Array(camera_app.last_subjects)]
		if away.has("stove") or not camera_app.last_subjects.has("stove"):
			problems.append("the photos name what they show wrong (away %s, at the stove %s)" % [away, camera_app.last_subjects])
		if CameraApp.subjects_of(camera_app.last_photo) != camera_app.last_subjects:
			problems.append("the names of what the photo shows are not kept with it")
	if int(device.sounds_played.get(&"phone_shutter", 0)) != shutters + photos:
		problems.append("the left button in the camera mode took %d photos, not %d" % [int(device.sounds_played.get(&"phone_shutter", 0)) - shutters, photos])
	# Back where the player started, then back to the phone by the right button.
	_player.place_at(start.origin, -start.basis.z)
	await _physics_frames(3)
	click.button_index = MOUSE_BUTTON_RIGHT
	_aim_phone(click, true)
	await _seconds(PhoneCarry.AIM_SEC + 0.3)
	if _phone.is_aiming() or not _player.is_focused() or device.os.current_app() != &"":
		problems.append("the right button did not lead back to the phone")
	problems.append_array(_phone_view_problems("after_camera", out))
	return {"problems": problems, "photos": photos}


## Test helper: how far the phone is from where the grip puts it in the hand (m), read after the
## skeleton's modifiers of one frame.
func _phone_hand_gap() -> float:
	var skeleton: Skeleton3D = _player.rig.get_skeleton()
	var hold: CharacterPhoneHold = _player.rig.phone_hold()
	if skeleton == null or hold == null:
		return INF
	var hand: int = skeleton.find_bone("RightHand")
	var measured: Array[float] = []
	var measure: Callable = func() -> void:
		var in_hand: Transform3D = skeleton.global_transform * skeleton.get_bone_global_pose(hand) * hold.socket()
		measured.append(in_hand.origin.distance_to(_phone.device.global_position))
	skeleton.skeleton_updated.connect(measure, CONNECT_ONE_SHOT)
	for _frame: int in range(30):
		if not measured.is_empty():
			break
		await get_tree().process_frame
	if skeleton.skeleton_updated.is_connected(measure):
		skeleton.skeleton_updated.disconnect(measure)
	return measured[0] if not measured.is_empty() else INF


## Test helper: how much a picture varies, the standard deviation of its brightness (0 = one flat colour).
static func _image_spread(image: Image) -> float:
	if image == null or image.is_empty():
		return 0.0
	var small: Image = image.duplicate() as Image
	if small.is_compressed():
		small.decompress()
	small.convert(Image.FORMAT_RGB8)
	small.resize(32, 32, Image.INTERPOLATE_BILINEAR)
	var values: PackedFloat32Array = PackedFloat32Array()
	var total: float = 0.0
	for y: int in range(32):
		for x: int in range(32):
			var brightness: float = small.get_pixel(x, y).get_luminance()
			values.append(brightness)
			total += brightness
	var mean: float = total / values.size()
	var spread: float = 0.0
	for value: float in values:
		spread += (value - mean) * (value - mean)
	return sqrt(spread / values.size())


func _run_autotest() -> void:
	DirAccess.make_dir_recursive_absolute(_autotest_dir)
	var problems: PackedStringArray = PackedStringArray()
	var report: Dictionary = {}
	var who: int = _player.participant_id
	var room_size: Dictionary = _room.data["room"]
	var half_x: float = float(room_size["half_x"])
	var half_z: float = float(room_size["half_z"])
	if _room.missing_materials.size() > 0:
		problems.append("room materials without a look entry: %s" % ", ".join(_room.missing_materials))
	if not _player.rig.is_modular() or _player.rig.get_skeleton() == null:
		problems.append("the player character was not assembled")
	var rest: Dictionary[String, Vector3] = {}
	for prop_id: String in _props:
		rest[prop_id] = _props[prop_id].global_position
	await _seconds(1.0)

	# 0. The evening starts (G3 slice B): the friends come in and sit. (Step 10 then also shows that
	# nobody pushed a prop on the way.)
	var arrival: Dictionary = {}
	problems.append_array(await _test_arrival(arrival))
	report["arrival"] = arrival
	var spawn_at: Transform3D = _room.spawn_transform()
	_player.place_at(spawn_at.origin, spawn_at.basis.z)
	await _seconds(0.3)

	# 1. Spawn, first person.
	if absf(_player.global_position.y) > 0.05:
		problems.append("the player does not stand on the floor (y = %.3f)" % _player.global_position.y)
	await _shot("01_spawn_first_person", true)

	# 2. Walk forward, then into a wall: the player moves and stays inside the room.
	var start: Vector3 = _player.global_position
	_player.set_move(Vector2(0.0, 1.0))
	await _seconds(1.0)
	_player.set_move(Vector2.ZERO)
	await _physics_frames(10)
	var walked: float = (_player.global_position - start).length()
	report["walked_m"] = snappedf(walked, 0.01)
	if walked < 1.2 or walked > 3.0:
		problems.append("walking 1 s moved the player %.2f m" % walked)
	await _shot("02_walking_view")
	_player.place_at(Vector3(-half_x + 1.0, 0.0, 2.6), Vector3(-1.0, 0.0, 0.0))
	_player.set_move(Vector2(0.0, 1.0), true)
	await _seconds(1.5)
	_player.set_move(Vector2.ZERO)
	var at_wall: Vector3 = _player.global_position
	report["at_wall_x"] = snappedf(at_wall.x, 0.01)
	if at_wall.x < -half_x + PlayerController.BODY_RADIUS - 0.03 or absf(at_wall.y) > 0.05:
		problems.append("the player got through the west wall (%.2f, %.2f)" % [at_wall.x, at_wall.y])

	# 3. Third person.
	var spawn: Transform3D = _room.spawn_transform()
	_player.place_at(spawn.origin + spawn.basis.z * 1.2, spawn.basis.z)
	_player.set_first_person(false)
	await _physics_frames(6)
	await _shot("03_third_person")
	# 3b. A small jump: about 40 cm up, no second jump in the air, back on the floor.
	var floor_y: float = _player.global_position.y
	if not _player.jump():
		problems.append("the player could not jump from the floor")
	var peak: float = 0.0
	var jumped_in_air: bool = false
	var jump_shot: bool = false
	for _step: int in range(120):
		await get_tree().physics_frame
		var height: float = _player.global_position.y - floor_y
		if height > 0.1 and _player.jump():
			jumped_in_air = true
		if height > peak:
			peak = height
		elif not jump_shot and peak > 0.2:
			jump_shot = true
			await _shot("03b_jump_third_person")
		if peak > 0.2 and _player.is_on_floor() and height < 0.01:
			break
	report["jump_peak_m"] = snappedf(peak, 0.01)
	if peak < 0.35 or peak > 0.45:
		problems.append("the jump went %.2f m high (0.35 to 0.45)" % peak)
	if jumped_in_air:
		problems.append("the player could jump again in the air")
	if not _player.is_on_floor() or absf(_player.global_position.y - floor_y) > 0.02:
		problems.append("the player did not land after the jump (%.3f m above the floor)" % (_player.global_position.y - floor_y))
	_player.set_first_person(true)

	# 4. Take a log, put it into the stove, light the stove.
	var stove_position: Vector3 = ClubhouseRoom._vec(_room.data["stove"]["position"])
	var stove_front: Vector3 = ClubhouseRoom._vec(_room.data["stove"]["front"])
	var log_body: PropBody = _props.get("log_6")
	if log_body == null:
		problems.append("no log to pick up")
	else:
		await _stand_and_look(log_body.global_position, stove_front + Vector3(-0.4, 0.0, 0.0), 1.1)
		var aimed: Node = _player.aim_target()
		if aimed != log_body:
			problems.append("aiming at the top log hits %s" % (String(aimed.name) if aimed != null else "nothing"))
		await _shot("04_aim_at_log", true)
		if not _act(_player, VERB_PRIMARY) or _state.held_prop(who) != "log_6":
			problems.append("the log was not picked up")
		await _seconds(0.6)
		report["carry_gap_m"] = snappedf((log_body.global_position - _player.hands().global_position).length(), 0.001)
		if (log_body.global_position - _player.hands().global_position).length() > 0.12:
			problems.append("the carried log does not follow the hands")
		await _stand_and_look(stove_position, stove_front, 1.25)
		await _seconds(0.4)
		await _shot("05_log_at_stove", true)
		# "Přiložit" with the piece in the hands is the whole action: the view goes to the door, the door opens by
		# itself and the piece goes in. The fire is still only laid, so the matches come next without leaving.
		if not _act(_player, VERB_INTERACT) or _station != _stove_station or not _stove_station.feeding():
			problems.append("'Přiložit' did not bring the player with the piece to the stove's door")
		else:
			await _wait_for(func() -> bool: return _room.stove.door_amount() >= 0.5, 3.0)
			await _shot("05a_piece_at_the_door", true)
			await _wait_for(func() -> bool: return not _stove_station.feeding(), 3.0)
			await _seconds(0.3)
		if _state.stove_logs() != 3 or _props.has("log_6") or not _state.held_prop(who).is_empty():
			problems.append("the log did not go into the stove")
		if _state.fire_level() > 0.0:
			problems.append("the stove burns before it was lit")
		if _station != _stove_station:
			problems.append("the player is not at the stove's door after laying the piece in")
		else:
			problems.append_array(await _light_stove_by_hand(true))
		if not _state.stove_lit:
			problems.append("the stove was not lit")
		await _seconds(StoveFire.CATCH_SEC + StoveFire.RISE_SEC + 0.5)
		report["fire_level"] = snappedf(_room.get_fire_level(), 0.01)
		if _room.get_fire_level() < 0.9:
			problems.append("the fire did not catch (level %.2f)" % _room.get_fire_level())
		await _shot("06_stove_lit", true)
		if _evening != null:
			var box_task: String = _evening.objective(true, false, true, false)
			report["objective_after_stove"] = _objective.text if _objective.visible else ""
			if report["objective_after_stove"] != box_task:
				problems.append("with the stove lit the objective is '%s', not '%s'" % [report["objective_after_stove"], box_task])

	# 5. Take the vase and throw it at the floor: it breaks into shards.
	var vase: PropBody = _props.get("vase")
	if vase == null:
		problems.append("no vase")
	else:
		var shard_count: int = vase.mesh_names.size()
		await _stand_and_look(vase.global_position + Vector3.UP * 0.13, Vector3(-1.0, 0.0, 0.0), 1.0)
		await _shot("07_aim_at_vase", true)
		if not _act(_player, VERB_PRIMARY) or _state.held_prop(who) != "vase":
			problems.append("the vase was not picked up")
		await _seconds(0.5)
		_move_player(Vector3(-1.2, 0.0, 2.3), Vector3(0.6, 0.0, -1.0))
		await _seconds(0.5)
		if not _state.prop_exists("vase"):
			problems.append("the vase broke while it was carried")
		_player.look_at_point(_player.eye_position() + Vector3(0.6, -0.55, -1.0))
		await _physics_frames(3)
		var with_vase: String = _prompt_text(_options(_player))
		if with_vase != "[LTM] Položit    [Podrž LTM] Hodit":
			problems.append("with the vase in the hand the prompt is '%s'" % with_vase)
		# The button held and let go throws.
		_throw_press = THROW_HOLD_SEC + 0.1
		left_released()
		await _seconds(1.6)
		report["shards"] = _shards.size()
		if _state.prop_exists("vase") or _shards.size() != shard_count:
			problems.append("the thrown vase did not break into %d shards (%d)" % [shard_count, _shards.size()])
		var escaped: int = 0
		for shard: RigidBody3D in _shards:
			var p: Vector3 = shard.global_transform * (shard.get_meta(&"center", Vector3.ZERO) as Vector3)
			if absf(p.x) > half_x or absf(p.z) > half_z or p.y < -0.05:
				escaped += 1
		if escaped > 0:
			problems.append("%d shards left the room" % escaped)
		if not _shards.is_empty():
			_player.look_at_point(_shards[0].global_transform * (_shards[0].get_meta(&"center", Vector3.ZERO) as Vector3))
		await _shot("08_vase_broken")

	# 6. Draw the curtains.
	var window: Dictionary = _room.data["window"]
	await _stand_and_look(ClubhouseRoom._vec(window["center"]), ClubhouseRoom._vec(window["normal"]), 1.7)
	await _shot("09_window_open", true)
	if not _act(_player, VERB_INTERACT) or not _state.curtains_closed:
		problems.append("the curtains were not drawn")
	await _seconds(CURTAIN_SEC + 0.3)
	report["curtains"] = snappedf(_room.get_curtains_closed(), 0.01)
	if _room.get_curtains_closed() < 0.99:
		problems.append("the curtains did not close (%.2f)" % _room.get_curtains_closed())
	await _shot("10_curtains_closed")

	# 7. Take the card game from the shelf and put it on the table.
	var cards: PropBody = _props.get("card_game")
	if cards == null:
		problems.append("no card game")
	else:
		await _stand_and_look(cards.global_position, Vector3(0.0, 0.0, 1.0), 1.0)
		await _shot("11_aim_at_cards", true)
		if not _act(_player, VERB_PRIMARY) or _state.held_prop(who) != "card_game":
			problems.append("the card game was not picked up")
		# Out of the shelf into the hands: quickly, without tipping over on the way (play test v03). On
		# its way the box turns from lying in the shelf to lying in the hands; tipped over, it is far
		# from both.
		var reach_s: float = -1.0
		var least_upright: float = 1.0
		for frame: int in range(30):
			await get_tree().physics_frame
			var up: Vector3 = cards.rest_up()
			least_upright = minf(least_upright, maxf(up.y, up.dot(_player.hands().global_basis.y)))
			if reach_s < 0.0 and cards.global_position.distance_to(_player.hands().global_position) < 0.05:
				reach_s = (frame + 1) / float(Engine.physics_ticks_per_second)
		report["box_pick_reach_s"] = snappedf(reach_s, 0.01)
		report["box_pick_least_upright"] = snappedf(least_upright, 0.01)
		if reach_s < 0.0 or reach_s > 0.3:
			problems.append("the card game took %.2f s from the shelf to the hands" % reach_s)
		if least_upright < 0.8:
			problems.append("the card game tipped over on its way out of the shelf (%.2f)" % least_upright)
		_phone_up()
		if _phone.is_up() or _notice_left <= 0.0:
			problems.append("the phone came out while the hands carried the card game")
		_notice_left = 0.0
		var table: Vector3 = _room.table_center()
		await _stand_and_look(table + Vector3(0.0, 0.0, 0.25), Vector3(0.0, 0.0, 1.0), 1.25)
		await _seconds(0.3)
		if not _act(_player, VERB_SECONDARY):
			problems.append("the card game could not be put down")
		await _seconds(1.0)
		var on_table: Vector3 = cards.global_position
		report["cards_height"] = snappedf(on_table.y - table.y, 0.001)
		if absf(on_table.y - table.y - cards.rest_offset) > 0.03 or Vector2(on_table.x - table.x, on_table.z - table.z).length() > 0.75:
			problems.append("the card game is not on the table (%.2f, %.2f, %.2f)" % [on_table.x, on_table.y, on_table.z])
		if cards.uprightness() < 0.95:
			problems.append("the card game fell over on the table")
		await _shot("12_cards_on_table")
		if _evening != null:
			var open_task: String = _evening.objective(true, true, true, false)
			report["objective_after_box"] = _objective.text if _objective.visible else ""
			if report["objective_after_box"] != open_task:
				problems.append("with the game on the table the objective is '%s', not '%s'" % [report["objective_after_box"], open_task])

	# 8. Sit down at the table, look around, stand up.
	var seat: Transform3D = _room.seat_transform("south")
	await _stand_and_look(seat.origin + Vector3.UP * 0.5, -seat.basis.z, 1.2)
	await _shot("13_aim_at_chair", true)
	if not _act(_player, VERB_INTERACT) or _state.seat_of(who) != "south":
		problems.append("the player did not sit down")
	await _seconds(0.8)
	var hands: float = await _lowest_hand_bone(_player.rig) - _room.table_center().y
	report["seated_hands_above_table"] = snappedf(hands, 0.001)
	if hands < 0.006 or hands > 0.04:
		problems.append("seated hands are %.3f m above the table" % hands)
	await _shot("14_seated_first_person", true)
	if _player.jump():
		problems.append("the seated player could jump")
	_player.set_first_person(false)
	await _physics_frames(6)
	await _shot("15_seated_third_person")
	_player.set_first_person(true)
	if not _act(_player, VERB_INTERACT) or not _state.seat_of(who).is_empty() or _player.mode != PlayerController.Mode.ROAM:
		problems.append("the player did not stand up")
	await _physics_frames(10)
	if absf(_player.global_position.y) > 0.05:
		problems.append("after standing up the player is at y = %.3f" % _player.global_position.y)

	# 9. Sit down again and play a whole card game by hand against the three friends.
	for frame: int in range(120):
		if _card_table.is_prepared():
			break
		await get_tree().process_frame
	await _stand_and_look(seat.origin + Vector3.UP * 0.5, -seat.basis.z, 1.2)
	_act(_player, VERB_INTERACT)
	await _seconds(0.7)
	if not _act(_player, VERB_FOCUS) or not _player.is_focused():
		problems.append("the focus on the table did not start")
	else:
		await _seconds(0.8)
		await _shot("16_focus_on_table", true)
		_phone_up()
		if _phone.is_up() or _notice_left <= 0.0:
			problems.append("the phone came out while the eyes were on the table")
		_notice_left = 0.0
		if _player.jump():
			problems.append("the player could jump while looking at the table")
		if cards != null:
			# The closed box up close: its look comes from the card edition (`CardBox`).
			var rest_view: Transform3D = _player.active_camera().global_transform
			await _test_zoom(cards.global_position, 4)
			await _shot("e_box_closed")
			await _test_zoom(cards.global_position, -4)
			if not _player.active_camera().global_transform.is_equal_approx(rest_view):
				problems.append("zooming out after the box did not lead back to the view at rest")
		var played: Dictionary = await _play_cards()
		problems.append_array(played["problems"])
		played.erase("problems")
		report.merge(played)
		report["objective_after_game"] = _objective.text if _objective.visible else ""
		if _objective.visible:
			problems.append("the objective line is still there after the game: '%s'" % _objective.text)
		_leave_focus()
		await _seconds(0.6)
		if _player.is_focused() or _player.active_camera().name != &"FirstPerson":
			problems.append("the view did not come back from the table")
	if not _act(_player, VERB_INTERACT) or not _state.seat_of(who).is_empty():
		problems.append("the player did not stand up after the card game")
	await _physics_frames(10)
	if not _state.can_pick_up(who, CARD_BOX_ID):
		problems.append("the packed card game cannot be picked up again (there %s, held by %d, on the table '%s', in the hand '%s', seat '%s')" % [
				_state.prop_exists(CARD_BOX_ID), int(_state._props.get(CARD_BOX_ID, {}).get("holder", -1)), _state.table_game_prop, _state.held_prop(who), _state.seat_of(who)])
	report["friends"] = _participants.size() - 1

	# 10. Props nobody touched are still where they started.
	var drift: float = 0.0
	var drifted: PackedStringArray = PackedStringArray()
	for prop_id: String in _props:
		if prop_id in ["log_6", "vase", "card_game"]:
			continue
		var moved: float = (_props[prop_id].global_position - rest[prop_id]).length()
		# The wood lies in a heap in the basket: taking the top piece lets the ones under it settle a little.
		var allowed: float = 0.08 if _state.prop_kind(prop_id) == ClubhouseState.KIND_LOG else 0.02
		drift = maxf(drift, moved)
		if moved > allowed:
			drifted.append("%s %.2f" % [prop_id, moved])
	report["untouched_prop_drift_m"] = snappedf(drift, 0.001)
	if not drifted.is_empty():
		problems.append("untouched props moved: %s" % ", ".join(drifted))

	# 10b. The phone: out of the pocket with Tab, every app through its screen, back into the pocket.
	var phoned: Dictionary = await _play_phone()
	problems.append_array(phoned["problems"])
	phoned.erase("problems")
	report["phone"] = phoned

	# 10c. The arcade and the PC: a game of Vesmírná hlídka with a saved score, the PC from power on to the blue screen and off.
	var stations: Dictionary = await _play_stations()
	problems.append_array(stations["problems"])
	stations.erase("problems")
	report["stations"] = stations

	# 10d. The room's controls (switches, sockets, drawers, the window) and the gramophone from sleeve to run-out.
	var controls: Dictionary = await _play_devices()
	problems.append_array(controls["problems"])
	controls.erase("problems")
	report["devices"] = controls

	# 11. Frame rate while walking around as the own character, friends at the table (each preset, Full HD).
	_player.place_at(spawn.origin + spawn.basis.z * 0.6, spawn.basis.z)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var fps: Dictionary = {}
	for preset: QualitySettings.Preset in [QualitySettings.Preset.SAVER, QualitySettings.Preset.LOW, QualitySettings.Preset.MEDIUM, QualitySettings.Preset.HIGH]:
		QualitySettings.apply(preset, _world, _room.environment)
		await _seconds(1.5)
		var frames_before: int = Engine.get_frames_drawn()
		var time_before: int = Time.get_ticks_usec()
		await _seconds(2.5)
		fps[QualitySettings.label(preset)] = snappedf(float(Engine.get_frames_drawn() - frames_before) * 1000000.0 / float(Time.get_ticks_usec() - time_before), 0.1)
	report["fps"] = fps

	# 12. Real mouse events reach the game: moving turns the view, a click arrives.
	problems.append_array(await _probe_real_input())

	print("GAME_REPORT %s" % JSON.stringify(report))
	print("GAME_OK" if problems.is_empty() else "GAME_FAIL %s" % "; ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)


## Tactical 4-bar pistol crosshair reticle + crisp screen-centre X hitmarker / killmarker / headshot double-burst.
class HitMarker extends Control:
	var _armed: bool = false
	var _bloom: float = 0.0
	var _aim: float = 0.0
	var _reload: float = 0.0
	var _flash: float = 0.0
	var _head: bool = false
	var _killed: bool = false

	func _init() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		custom_minimum_size = Vector2(88.0, 88.0)
		size = Vector2(88.0, 88.0)
		position = -size * 0.5
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false

	func sync_reticle(armed: bool, bloom: float, aim: float, flash: float, head: bool, killed: bool, allow_visible: bool, reload: float = 0.0) -> void:
		var show_now: bool = allow_visible and (armed or flash > 0.01)
		if not show_now:
			if visible:
				visible = false
				_flash = 0.0
				_armed = false
				_reload = 0.0
			return
		visible = true
		var dirty: bool = (_armed != armed) or absf(_bloom - bloom) > 0.005 or absf(_aim - aim) > 0.005 \
				or absf(_reload - reload) > 0.005 or absf(_flash - flash) > 0.005 or (_head != head) or (_killed != killed)
		_armed = armed
		_bloom = bloom
		_aim = aim
		_reload = reload
		_flash = flash
		_head = head
		_killed = killed
		if dirty:
			queue_redraw()

	func sync(flash: float, head: bool, killed: bool, allow_visible: bool) -> void:
		sync_reticle(false, 0.0, 0.0, flash, head, killed, allow_visible, 0.0)

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		if _armed:
			if _reload > 0.001:
				var ring_r: float = 13.5
				draw_arc(c, ring_r, 0.0, TAU, 32, Color(0.0, 0.0, 0.0, 0.55), 3.6, true)
				draw_arc(c, ring_r, -PI * 0.5, -PI * 0.5 + TAU * clampf(_reload, 0.0, 1.0), 32, Color(0.98, 0.84, 0.44, 0.92), 2.2, true)
			var gap: float = lerpf(6.5 + _bloom * 12.5, 3.6 + _bloom * 5.0, _aim)
			var length: float = lerpf(9.0, 7.0, _aim)
			var line_w: float = 2.0
			var alpha: float = lerpf(0.90, 0.96, _aim) * (0.35 if _reload > 0.001 else 1.0)
			var ink: Color = Color(0.98, 0.97, 0.92, alpha)
			if _flash > 0.01:
				ink = ink.lerp(Color(1.0, 0.34, 0.24, alpha), minf(_flash * 1.5, 1.0))
			var outline: Color = Color(0.0, 0.0, 0.0, alpha * 0.72)
			for axis: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
				var p0: Vector2 = c + axis * gap
				var p1: Vector2 = c + axis * (gap + length)
				draw_line(p0 - axis * 0.8, p1 + axis * 0.8, outline, line_w + 2.0, true)
				draw_line(p0, p1, ink, line_w, true)
			draw_circle(c, 2.2, outline, true, -1.0, true)
			draw_circle(c, 1.4, ink, true, -1.0, true)
		if _flash <= 0.01:
			return
		var expand: float = (1.0 - _flash) * (10.0 if _killed else 6.0)
		var inner: float = 6.0 + expand
		var outer: float = (17.0 if _head else (15.0 if _killed else 12.0)) + expand
		var width: float = 2.8 if _killed else 2.0
		var col: Color = Color(1.0, 0.24, 0.18, _flash) if _killed else Color(1.0, 0.96, 0.90, _flash * 0.92)
		var shadow: Color = Color(0.0, 0.0, 0.0, _flash * 0.65)
		for dir: Vector2 in [Vector2(1.0, 1.0), Vector2(-1.0, 1.0), Vector2(1.0, -1.0), Vector2(-1.0, -1.0)]:
			var n: Vector2 = dir.normalized()
			draw_line(c + n * inner, c + n * outer, shadow, width + 2.0, true)
			draw_line(c + n * inner, c + n * outer, col, width, true)
			if _head and _killed:
				var gold: Color = Color(1.0, 0.84, 0.36, _flash * 0.95)
				draw_line(c + n * (outer + 3.0), c + n * (outer + 8.0), shadow, 3.6, true)
				draw_line(c + n * (outer + 3.0), c + n * (outer + 8.0), gold, 2.0, true)
