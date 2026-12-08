class_name WoknaContent
extends RefCounted
## What the clubhouse PC's "Wokna XP" shows, in Czech: the BIOS lines, the desktop icons, the programs,
## the documents and the blue screen. A parody with names of its own (no real product's names or logos).
## `WoknaOs` reads it; change the texts here, not in the drawing code.

const SYSTEM_NAME: String = "Wokna"
const SYSTEM_EDITION: String = "XP"
const SYSTEM_TAGLINE: String = "Klubová edice"
const USER_NAME: String = "Klubovna"

## The BIOS screen, one line every BIOS_LINE_SEC; "{mem}" counts the memory test up.
const BIOS_LINES: Array[String] = [
	"Klubovna BIOS v1.07   (C) 1998 Klubovna a spol.",
	"",
	"Procesor: Kometa 486DX2, 66 MHz",
	"Test paměti: {mem} KB OK",
	"",
	"Pevný disk: KLUB-DISK 2 GB",
	"Disketová jednotka A: 1,44 MB",
	"Mechanika CD-ROM: 24x",
	"",
	"Myš: nalezena (kulička trochu drhne)",
	"Klávesnice: nalezena",
	"",
	"Spouštím Wokna XP...",
]
const BIOS_MEMORY_KB: int = 65536

## Desktop icons, top to bottom: the program each opens.
const ICONS: Array[Dictionary] = [
	{"app": "computer", "label": "Tento počítač", "icon": "computer"},
	{"app": "documents", "label": "Dokumenty", "icon": "folder"},
	{"app": "internet", "label": "Internet", "icon": "globe"},
	{"app": "notepad", "label": "Poznámkový blok", "icon": "notepad"},
	{"app": "paint", "label": "Malování", "icon": "paint"},
	{"app": "trash", "label": "Koš", "icon": "trash"},
]

## Programs: window title, window size (px) and icon.
const APPS: Dictionary[String, Dictionary] = {
	"computer": {"title": "Tento počítač", "size": [430, 290], "icon": "computer"},
	"documents": {"title": "Dokumenty", "size": [430, 290], "icon": "folder"},
	"internet": {"title": "Internetový prohlížeč", "size": [520, 360], "icon": "globe"},
	"notepad": {"title": "Poznámkový blok", "size": [450, 330], "icon": "notepad"},
	"paint": {"title": "Malování", "size": [490, 380], "icon": "paint"},
	"trash": {"title": "Koš", "size": [360, 240], "icon": "trash"},
}
const UNTITLED: String = "Bez názvu"

## The start menu, top to bottom; "Vypnout počítač" sits in the menu's bottom bar.
const START_ITEMS: Array[Dictionary] = [
	{"app": "internet", "label": "Internet"},
	{"app": "notepad", "label": "Poznámkový blok"},
	{"app": "paint", "label": "Malování"},
	{"app": "documents", "label": "Dokumenty"},
	{"app": "computer", "label": "Tento počítač"},
]
const SHUTDOWN_LABEL: String = "Vypnout počítač"

const NOTEPAD_MENU: String = "Soubor   Úpravy   Formát   Zobrazit   Nápověda"
const PAINT_MENU: String = "Soubor   Úpravy   Zobrazit   Obrázek   Barvy   Nápověda"

## Files in "Dokumenty": a double click opens one in the notepad.
const DOCUMENTS: Array[Dictionary] = [
	{"name": "tajny_plan.txt", "text": "TAJNÝ PLÁN KLUBOVNY\n\n1. Nakoupit sušenky.\n2. Překonat rekord ve Vesmírné hlídce.\n3. Nikomu neříkat heslo do klubovny.\n   (Je to KAKAO.)"},
	{"name": "nakup.txt", "text": "Nákup:\n- dřevo do kamen\n- baterky do ovladače\n- 3x párek v rohlíku\n- větší květináč pro kytku"},
	{"name": "ukol_z_matiky.txt", "text": "Úkol z matiky\n\n12 x 7 = 84\n144 : 12 = 12\n\nPozn.: zeptat se, jestli se smí počítat na kalkulačce v mobilu."},
]
const DOCUMENTS_STATUS: String = "Objektů: 3"

## Drives in "Tento počítač": a click shows the line in the status bar.
const DRIVES: Array[Dictionary] = [
	{"label": "Disketa (A:)", "icon": "floppy", "info": "V jednotce A: není disketa."},
	{"label": "Místní disk (C:)", "icon": "drive", "info": "Volné místo: 12 MB z 2 GB. Zbytek zabírají fotky koček."},
	{"label": "Jednotka CD (D:)", "icon": "cd", "info": "V jednotce je CD „Nejlepší koledy 1998“."},
]
const COMPUTER_STATUS: String = "Vyberte jednotku."

const TRASH_TEXT: String = "Koš je prázdný.\nNěkdo ho vysypal i se svačinou."

const INTERNET_ADDRESS: String = "http://www.klubovna.cz/"
const INTERNET_DIALING: String = "Vytáčím připojení"
const INTERNET_TITLE: String = "Stránku nelze zobrazit"
const INTERNET_LINES: Array[String] = [
	"Modem se nemůže připojit, protože někdo zrovna volá z pevné linky.",
	"",
	"Zkuste toto:",
	"•  Požádejte babičku, ať zavěsí.",
	"•  Zkontrolujte, zda je kabel v zásuvce (ne v kamnech).",
	"•  Zahrajte si mezitím Vesmírnou hlídku na automatu.",
]

const WELCOME_TEXT: String = "Vítejte"
const WELCOME_WAIT: String = "Načítám vaše nastavení..."
const SHUTDOWN_TEXT: String = "Ukončuji Wokna..."

## The blue screen. The first line is printed inverted, "{dump}" counts the memory dump up to 100.
const BSOD_LINES: Array[String] = [
	" Wokna ",
	"",
	"Byl zjištěn problém a Wokna byla ukončena, aby nedošlo k poškození klubovny.",
	"",
	"PŘÍLIŠ_MNOHO_PRÁCE_V_KLUBOVNĚ",
	"",
	"Pokud tuto chybovou obrazovku vidíte poprvé, restartujte počítač.",
	"Pokud ji vidíte znovu, nechte počítač počítačem a jděte si zahrát Vesmírnou hlídku.",
	"",
	"Zkontrolujte, zda je v kamnech zatopeno a zda nikdo nesedí na kabelu od myši.",
	"",
	"Technické informace:",
	"",
	"*** STOP: 0x0000DEAD (0xC0FFEE00, 0x00000042, 0xBADF00D0, 0x00000000)",
	"",
	"***  KLUBOVNA.SYS - adresa F00D1234, základ DEADBEEF",
	"",
	"Ukládám obsah paměti na disketu: {dump} %",
	"",
	"Stiskněte libovolnou klávesu pro restart.",
]
