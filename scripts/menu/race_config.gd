class_name RaceConfig
extends RefCounted
## What the front end picked, handed to the race scene (and back, so the
## menus come up where you left them). Static, so it survives the scene
## change.

## Set by the front end; the race scene ignores the rest while false.
static var active := false
static var track_folder := ""
static var track_section := ""
## Car section name (a variant such as "mustang2" when the driver has one).
static var car_name := ""
## Paint job / driver, e.g. "pablo".
static var skin := ""
static var difficulty := "medium"
static var laps := 0
static var time_trial := false
## A championship race: the result goes to Championship.current().
static var championship := false
## Fox and Hounds: minutes as the fox to win; 0 for a race.
static var fox_minutes := 0
## A network race: the grid and everything else come from Net (scripts/net).
static var net := false
## Where the menus were, so returning lands on the track screen with the
## same choices: {step, mode, difficulty, track, car, driver}.
static var menu_state := {}
