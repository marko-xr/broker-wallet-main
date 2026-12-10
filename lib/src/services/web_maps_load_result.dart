/// How loading the Maps JavaScript API ended.
enum WebMapsLoadResult {
  /// `google.maps` is present.
  loaded,

  /// No key was compiled in for the selected environment: nothing was loaded.
  noKey,

  /// The script failed or timed out.
  failed,
}
