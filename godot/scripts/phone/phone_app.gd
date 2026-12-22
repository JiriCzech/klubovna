class_name PhoneApp
extends Control
## One app on the phone. The phone system (`PhoneOS`) makes it, shows it between the status bar and
## the home bar, and passes keys and time to it. Subclasses override the hooks below.

## The phone system the app runs in (set before `build()`).
var os: PhoneOS = null


## Makes the app's controls once, after `os` is set.
func build() -> void:
	pass


## The app comes on the screen.
func opened() -> void:
	pass


## The app leaves the screen (another app, home, or the phone goes away).
func closed() -> void:
	pass


## The back key or gesture: true when the app went back inside itself, false to leave the app.
func back() -> bool:
	return false


## A key while the app is on the screen; true when the app used it.
func key(_keycode: Key) -> bool:
	return false


## A keyboard event while the app is on the screen; true when the app used it as typing.
func type_key(_event: InputEventKey) -> bool:
	return false


## Every frame while the phone is on (also when the app is not on the screen).
func tick(_delta: float) -> void:
	pass
