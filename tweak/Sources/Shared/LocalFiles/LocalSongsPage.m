// Mod Settings > Features > Your songs: Import songs… opens Files for songs or a folder of them, and every audio file
// in Spotify's Documents is listed below it, a swipe deleting one. Spotify picks the files up on its own (LocalSongs.h).
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "Core/SGCore.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "LocalSongs.h"

#define SGKeyLocalSongsToldWhere @"spotifyglass.localSongs.toldWhere"

static void showAlert(UIViewController *owner, NSString *title, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [owner presentViewController:alert animated:YES completion:nil];
}

static NSString *sizeText(unsigned long long bytes) {
    return [NSByteCountFormatter stringFromByteCount:(long long)bytes countStyle:NSByteCountFormatterCountStyleFile];
}

@interface SGLocalSongsListPage : SGPage <UIDocumentPickerDelegate>
@end

@implementation SGLocalSongsListPage {
    NSArray<NSString *> *_files;
    UIView *_footer;
}

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = @"Your songs";
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _footer = SGNote(@"Songs show in Your Library > Local Files a few seconds after they are imported, while Spotify's "
                      "Settings > Apps and devices > Local audio files is on. MP3, AAC and ALAC (.m4a), FLAC, WAV and AIFF "
                      "play; Ogg is skipped. Their title, artist, album and cover come from the file's own tags, and Edit info "
                      "in a song's menu changes them. The files are also in the Files app under On My iPhone > Spotify. "
                      "Swipe left on a song to delete it.");
    self.tableView.tableFooterView = _footer;
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    SGFitNote(self.tableView, _footer, 16, 24);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadFiles];
}

- (void)reloadFiles {
    _files = SGLocalSongFiles();
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return 2;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? 1 : MAX((NSInteger)_files.count, 1);
}

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    if (section == 0) return nil;
    unsigned long long total = 0;
    for (NSString *file in _files) total += SGLocalSongSize(file);
    NSString *title = _files.count ? [NSString stringWithFormat:@"Songs · %lu · %@", (unsigned long)_files.count, sizeText(total)] : @"Songs";
    return SGSectionHeader(table, title);
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    return section == 0 ? SGSectionGap : SGSectionHeaderHeight;
}

- (UIView *)tableView:(UITableView *)table viewForFooterInSection:(NSInteger)section {
    return nil;
}

- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    return CGFLOAT_MIN;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == 0) {
        UITableViewCell *cell = SGDequeueCell(table, @"import");
        SGFillCell(cell, @"Import songs…", @"Songs or a folder of them, from Files", nil, @"square.and.arrow.down");
        cell.accessibilityIdentifier = @"Spotifried.LocalSongs.Import";
        return cell;
    }
    UITableViewCell *cell = SGDequeueCell(table, @"song");
    if (!_files.count) {
        SGFillCell(cell, @"No songs yet", nil, SGGrey(), nil);
        return cell;
    }
    NSString *file = _files[(NSUInteger)path.row];
    NSString *folder = file.stringByDeletingLastPathComponent;
    NSString *detail = folder.length ? [NSString stringWithFormat:@"%@ · %@", folder, sizeText(SGLocalSongSize(file))] : sizeText(SGLocalSongSize(file));
    SGFillCell(cell, file.lastPathComponent.stringByDeletingPathExtension, detail, nil, @"music.note");
    return cell;
}

- (BOOL)tableView:(UITableView *)table shouldHighlightRowAtIndexPath:(NSIndexPath *)path {
    return path.section == 0;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section != 0) return;
    // Not a copy: a folder cannot be copied by the picker, so each URL is read inside its security scope instead.
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[UTTypeAudio, UTTypeFolder] asCopy:NO];
    picker.allowsMultipleSelection = YES;
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)table trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section != 1 || !_files.count) return nil;
    NSString *file = _files[(NSUInteger)path.row];
    UIContextualAction *delete = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Delete"
        handler:^(UIContextualAction *action, UIView *view, void (^done)(BOOL)) {
            BOOL deleted = SGDeleteLocalSong(file);
            if (deleted) [self reloadFiles];
            else showAlert(self, @"Could not delete the song", nil);
            done(deleted);
        }];
    delete.image = [UIImage systemImageNamed:@"trash"];
    return [UISwipeActionsConfiguration configurationWithActions:@[delete]];
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSInteger skipped = 0;
    NSError *error = nil;
    NSArray<NSString *> *copied = SGImportLocalSongs(urls, &skipped, &error);
    [self reloadFiles];
    if (!copied.count) {
        showAlert(self, @"No songs imported", error.localizedDescription ?: @"Pick MP3, AAC, ALAC, FLAC, WAV or AIFF files, or a folder holding some.");
        return;
    }
    NSMutableString *message = [NSMutableString stringWithFormat:@"%lu %@ in Your Library > Local Files in a few seconds.",
                                (unsigned long)copied.count, copied.count == 1 ? @"song shows" : @"songs show"];
    if (skipped) [message appendFormat:@" %ld %@ skipped: not a format Spotify plays.", (long)skipped, skipped == 1 ? @"file was" : @"files were"];
    // Once: where the switch is, since Spotify shows nothing while it is off and the mod cannot read it.
    if (!SGFlag(SGKeyLocalSongsToldWhere, NO)) {
        [message appendString:@"\n\nIf they don't, turn on Settings > Apps and devices > Local audio files."];
        SGSetEnabled(SGKeyLocalSongsToldWhere, YES);
    }
    showAlert(self, copied.count == 1 ? @"Song imported" : @"Songs imported", message);
}

@end

UIViewController *SGLocalSongsPage(void) {
    return [SGLocalSongsListPage new];
}
