slint::include_modules!();

mod app;
mod render;
mod theme;

fn main() -> Result<(), slint::PlatformError> {
    let ui = AppWindow::new()?;
    let _backend = app::start(&ui);
    ui.run()
}
