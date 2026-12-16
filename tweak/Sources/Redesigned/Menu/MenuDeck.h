// The menus Amp '97 and Terminal draw as their own windows over Spotify's (Menu/MenuDeck.x), to the concept approved on
// 2026-12-11 (docs/concepts/menus/index.html). Main thread only.
#import <UIKit/UIKit.h>

// Amp '97 or Terminal: the themes that draw these menus.
BOOL SGRMenuDeckOn(void);

// One row of Spotify's Settings (its first page, the one with the quick tiles) drawn as the theme's: `first` and `last`
// among the rows that make one group. `quick` for the tiles' row, `alone` for Log out. Call on every layout of the cell.
void SGRMenuDeckSettingsCell(UICollectionViewCell *cell, BOOL quick, BOOL alone, BOOL first, BOOL last, NSInteger number);
// Takes the drawing away from a cell reused for some other row.
void SGRMenuDeckSettingsClear(UICollectionViewCell *cell);
