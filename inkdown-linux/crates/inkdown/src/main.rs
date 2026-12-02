//! Inkdown for Linux — a native mathematical writing workspace.

mod app;
mod chart_view;
mod document_view;
mod graph_view;
mod math_layout;
mod panels;
mod theme;

fn main() -> eframe::Result {
    let options = eframe::NativeOptions {
        viewport: eframe::egui::ViewportBuilder::default()
            .with_title("Inkdown")
            .with_inner_size([1220.0, 860.0])
            .with_min_inner_size([720.0, 520.0])
            .with_icon(icon()),
        renderer: eframe::Renderer::Glow,
        ..Default::default()
    };
    eframe::run_native(
        "Inkdown",
        options,
        Box::new(|cc| Ok(Box::new(app::InkdownApp::new(cc)))),
    )
}

/// A simple green page mark, generated at runtime so the binary needs no
/// external icon file at startup.
fn icon() -> eframe::egui::IconData {
    let size = 64u32;
    let mut rgba = vec![0u8; (size * size * 4) as usize];
    let margin = 8i32;
    for y in 0..size as i32 {
        for x in 0..size as i32 {
            let index = ((y as u32 * size + x as u32) * 4) as usize;
            if x < margin || y < margin || x >= size as i32 - margin || y >= size as i32 - margin {
                rgba[index..index + 4].copy_from_slice(&[0, 0, 0, 0]);
                continue;
            }
            // Rounded corners.
            let corner = 12i32;
            let near_x = (x - margin).min(size as i32 - margin - 1 - x);
            let near_y = (y - margin).min(size as i32 - margin - 1 - y);
            if near_x < corner && near_y < corner {
                let dx = corner - near_x;
                let dy = corner - near_y;
                if dx * dx + dy * dy > corner * corner {
                    rgba[index..index + 4].copy_from_slice(&[0, 0, 0, 0]);
                    continue;
                }
            }
            let green = [47u8, 107, 79];
            let paper = [255u8, 253, 248];
            // A white page with a few ink lines.
            let page = x > 18 && x < 46 && y > 14 && y < 50;
            let line = page && ((y - 22) % 7 == 0) && x > 22 && x < 42;
            let color = if line { [47, 107, 79] } else if page { paper } else { green };
            rgba[index..index + 4].copy_from_slice(&[color[0], color[1], color[2], 255]);
        }
    }
    eframe::egui::IconData { rgba, width: size, height: size }
}
