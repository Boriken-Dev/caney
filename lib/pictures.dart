/// Pictures from anywhere, refused when too large to decode and decoded no larger than drawn: [AppPicture].
/// See `src/pictures/AGENTS.md`.
library;

export 'src/pictures/limits.dart'
    show PictureFailure, PictureFailureKind, PictureLimits;
export 'src/pictures/picture.dart' show AppPicture, PictureWebMode;
export 'src/pictures/provider.dart' show PictureFetcher;
