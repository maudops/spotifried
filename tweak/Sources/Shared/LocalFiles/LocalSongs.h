// Your own songs, under either look. Spotify already plays audio files kept in its Documents folder as local files
// (Your Library > Local Files) once Settings > Apps and devices > Local audio files is on: it scans Documents and its
// subfolders while it runs and picks new files up within seconds (checked 2026-11-26 on 9.1.90, iOS 27.2: MP3, AAC
// and ALAC .m4a, FLAC, WAV and AIFF listed and played; Ogg Vorbis never listed). What it lacks is a way in from the
// phone itself, so the mod copies picked files into Documents/Imported and lists every audio file there to delete.
//
//     LocalSongs.m       the folder, the copy and the list
//     LocalSongsPage.m   Mod Settings > Features > Your songs
#import <UIKit/UIKit.h>

// The formats Spotify was seen to list and play, by extension.
NSArray<NSString *> *SGLocalSongExtensions(void);

// Every audio file under Documents, any folder, by its path relative to Documents, sorted. Main thread.
NSArray<NSString *> *SGLocalSongFiles(void);
unsigned long long SGLocalSongSize(NSString *relativePath);
NSString *SGLocalSongsDirectory(void);   // Documents/Imported, made on first use

// Copies `url` (a file or a folder of them) into Documents/Imported, a number added to a name already taken. Files of
// a format Spotify does not play are skipped and counted. Answers the names copied. Main thread.
NSArray<NSString *> *SGImportLocalSongs(NSArray<NSURL *> *urls, NSInteger *skipped, NSError **error);
BOOL SGDeleteLocalSong(NSString *relativePath);

// Posted on the main thread after an import or a delete.
extern NSNotificationName const SGLocalSongsDidChangeNotification;

UIViewController *SGLocalSongsPage(void);
