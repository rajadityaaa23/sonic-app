/// Lightweight runtime settings for Sonic on Windows.
#[derive(Debug, Clone)]
pub struct AppConfig {
    pub album_backdrop: bool,
    pub backdrop_opacity: f32,
    pub backdrop_blur_radius: usize,
    pub ambient_mode_fullscreen: bool,
    pub idle_fade_seconds: f64,
    pub reduce_motion: bool,
}

impl Default for AppConfig {
    fn default() -> Self {
        Self {
            album_backdrop: true,
            backdrop_opacity: 0.42,
            backdrop_blur_radius: 6,
            ambient_mode_fullscreen: true,
            idle_fade_seconds: 5.0,
            reduce_motion: false,
        }
    }
}
