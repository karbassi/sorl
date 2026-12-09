import Foundation

/// Shaped like real yt-dlp output, with every video, channel, playlist and stream replaced by a placeholder so the repo
/// links to no real media.
enum Fixtures {
    /// Trimmed `yt-dlp -j` output (yt-dlp 2026.08.19, format 140 via the visionos client).
    static let videoJSON = """
    {"id": "test-vid_02", "title": "Sample Video - Test Fixture", "thumbnail": "https://media.example.com/test-vid_02.webp", "description": "…", "channel_id": "UCtestChannel_0001", "channel_url": "https://www.youtube.com/channel/UCtestChannel_0001", "duration": 635, "view_count": 20469130, "age_limit": 0, "webpage_url": "https://www.youtube.com/watch?v=test-vid_02", "categories": ["Film & Animation"], "playable_in_embed": true, "live_status": "not_live", "channel": "Sample Channel", "channel_follower_count": 1240000, "uploader": "Sample Channel", "uploader_id": "@SampleChannel", "upload_date": "20141110", "timestamp": 1415628355, "availability": "public", "extractor": "youtube", "extractor_key": "Youtube", "display_id": "test-vid_02", "fulltitle": "Sample Video - Test Fixture", "duration_string": "10:35", "is_live": false, "was_live": false, "epoch": 1788542467, "asr": 44100, "filesize": 10285173, "format_id": "140", "format_note": "medium", "source_preference": -1, "audio_channels": 2, "quality": 3.0, "has_drm": false, "tbr": 129.481, "language": "en", "ext": "m4a", "vcodec": "none", "acodec": "mp4a.40.2", "container": "m4a_dash", "url": "https://media.example.com/videoplayback?expire=1788564066&itag=140&source=youtube&requiressl=yes&mime=audio%2Fmp4&dur=634.624&c=VISIONOS&sig=abc", "protocol": "https", "video_ext": "none", "audio_ext": "m4a", "abr": 129.481, "resolution": "audio only", "http_headers": {"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/139.0.0.0 Safari/537.36", "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", "Accept-Language": "en-us,en;q=0.5", "Sec-Fetch-Mode": "navigate"}, "format": "140 - audio only (medium)", "_type": "video"}
    """

    /// Trimmed `yt-dlp -j` output for a SoundCloud track (progressive MP3, no `channel`, non-ytimg art, no expiry).
    static let soundcloudTrackJSON = """
    {"id": "100000001", "title": "Sample Artist - Sample Track (Preview)", "uploader": "Sample Artist", "duration": 143.206, "webpage_url": "https://soundcloud.com/sample-artist/sample-track", "thumbnail": "https://media.example.com/sample-track-original.jpg", "url": "https://media.example.com/sample-track.mp3", "ext": "mp3", "acodec": "mp3", "extractor": "soundcloud", "http_headers": {"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/150.0.0.0 Safari/537.36"}}
    """

    /// Like `soundcloudTrackJSON`, but the HLS AAC format yt-dlp picks for most SoundCloud tracks.
    static let soundcloudHLSJSON = """
    {"id": "100000002", "title": "Sample Artist - Sample HLS Track", "uploader": "Sample Artist", "duration": 143.206, "webpage_url": "https://soundcloud.com/sample-artist/sample-hls-track", "thumbnail": "https://media.example.com/sample-track-original.jpg", "url": "https://media.example.com/sample-track/playlist.m3u8?expires=1788564066&Signature=abc", "protocol": "m3u8_native", "ext": "m4a", "acodec": "mp4a.40.2", "extractor": "soundcloud", "http_headers": {"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/150.0.0.0 Safari/537.36"}}
    """

    /// Trimmed `yt-dlp -j` output for a DJ mix: the first four of its 29 chapters (yt-dlp 2026.08.19).
    static let mixJSON = """
    {"id": "testMix0001", "title": "Sample DJ Mix", "duration": 7115, "webpage_url": "https://www.youtube.com/watch?v=testMix0001", "channel": "Sample DJ", "uploader": "Sample DJ", "extractor": "youtube", "ext": "m4a", "acodec": "mp4a.40.2", "url": "https://media.example.com/videoplayback?expire=1788564066&itag=140&source=youtube&mime=audio%2Fmp4&dur=7115.000&c=VISIONOS&sig=abc", "chapters": [{"start_time": 0.0, "title": "Artist One - Track One (Original Mix)", "end_time": 254.0}, {"start_time": 254.0, "title": "Artist Two - Track Two (Extended Mix)", "end_time": 502.0}, {"start_time": 502.0, "title": "Artist Two - Track Three (Extended)", "end_time": 690.0}, {"start_time": 690.0, "title": "Artist Three, Artist Four - Track Four (Extended Mix)", "end_time": 967.0}]}
    """

    static let playlistLines = """
    {"_type": "url", "ie_key": "Youtube", "id": "testVideo03", "url": "https://www.youtube.com/watch?v=testVideo03", "title": "Keynote — Sample Conference", "duration": 1508, "channel": "Sample Channel", "playlist_title": "Sample Conference", "playlist_id": "PLtestPlaylist_0001", "playlist_index": 1}
    {"_type": "url", "ie_key": "Youtube", "id": "testVideo04", "url": "https://www.youtube.com/watch?v=testVideo04", "title": "Second Talk", "duration": 1248, "channel": "Sample Channel", "playlist_title": "Sample Conference", "playlist_id": "PLtestPlaylist_0001", "playlist_index": 2}
    {"_type": "url", "ie_key": "Youtube", "id": "privateXXXX", "url": "https://www.youtube.com/watch?v=privateXXXX", "title": "[Private video]", "duration": null, "channel": null, "playlist_title": "Sample Conference", "playlist_id": "PLtestPlaylist_0001", "playlist_index": 3}
    not json at all
    {"_type": "url", "ie_key": "Youtube", "id": "thirdVideo1", "title": "Third", "duration": 60, "playlist_title": "Sample Conference", "playlist_id": "PLtestPlaylist_0001", "playlist_index": 4}
    """
}
