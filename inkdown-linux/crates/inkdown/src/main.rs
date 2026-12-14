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

/// The Inkdown mark, drawn in memory so the binary needs no external icon file
/// at startup. The geometry and palette follow `assets/inkdown.svg`: a pale
/// paper tile with a faint ink-dot grid, a highlighter swipe, a hand-drawn
/// underline, and a bold hash mark.
fn icon() -> eframe::egui::IconData {
    const SIZE: u32 = 64;
    const SAMPLES: u32 = 4;

    let underline = curve_points(
        [238.0, 684.0],
        [405.0, 780.0],
        [624.0, 634.0],
        [804.0, 722.0],
    );
    let hash_strokes = [
        ([425.0, 350.0], [397.0, 620.0]),
        ([614.0, 350.0], [586.0, 620.0]),
        ([336.0, 428.0], [702.0, 445.0]),
        ([322.0, 532.0], [688.0, 549.0]),
    ];

    let mut rgba = vec![0u8; (SIZE * SIZE * 4) as usize];
    for y in 0..SIZE {
        for x in 0..SIZE {
            let mut premultiplied = [0.0f32; 3];
            let mut alpha = 0.0f32;
            for sy in 0..SAMPLES {
                for sx in 0..SAMPLES {
                    let u = (x as f32 + (sx as f32 + 0.5) / SAMPLES as f32) * 1024.0 / SIZE as f32;
                    let v = (y as f32 + (sy as f32 + 0.5) / SAMPLES as f32) * 1024.0 / SIZE as f32;
                    let sample = icon_sample(u, v, &underline, &hash_strokes);
                    alpha += sample[3];
                    for channel in 0..3 {
                        premultiplied[channel] += sample[channel] * sample[3];
                    }
                }
            }
            let samples = (SAMPLES * SAMPLES) as f32;
            let coverage = alpha / samples;
            let index = ((y * SIZE + x) * 4) as usize;
            for channel in 0..3 {
                let value = if coverage > 0.0 {
                    premultiplied[channel] / samples / coverage
                } else {
                    0.0
                };
                rgba[index + channel] = (value.clamp(0.0, 1.0) * 255.0).round() as u8;
            }
            rgba[index + 3] = (coverage.clamp(0.0, 1.0) * 255.0).round() as u8;
        }
    }
    eframe::egui::IconData { rgba, width: SIZE, height: SIZE }
}

/// One colour sample of the icon at a point in the SVG's 1024-unit space.
fn icon_sample(
    u: f32,
    v: f32,
    underline: &[[f32; 2]],
    hash_strokes: &[([f32; 2], [f32; 2]); 4],
) -> [f32; 4] {
    const PAPER_TOP: [f32; 3] = [0.984, 0.996, 0.973];
    const PAPER_BOTTOM: [f32; 3] = [0.863, 0.918, 0.839];
    const TILE_EDGE: [f32; 3] = [0.765, 0.835, 0.753];
    const DOT: [f32; 3] = [0.686, 0.769, 0.671];
    const SWIPE: [f32; 3] = [0.616, 0.733, 0.549];
    const UNDERLINE: [f32; 3] = [0.184, 0.420, 0.310];
    const HASH: [f32; 3] = [0.122, 0.165, 0.133];

    let tile = rounded_rect_distance(u, v, [512.0, 512.0], [450.0, 450.0], 205.0);
    let alpha = coverage(-tile, 1.2);
    if alpha <= 0.0 {
        return [0.0, 0.0, 0.0, 0.0];
    }

    // Pale paper, lit from the top-left and darkening toward the bottom-right.
    let gradient = (((u - 62.0) * 0.37 + (v - 62.0) * 0.93) / (900.0 * 1.30)).clamp(0.0, 1.0);
    let mut color = blend(PAPER_TOP, PAPER_BOTTOM, gradient);

    // Faint ink dots on a 46-unit grid that starts at (120, 120).
    let grid_x = (u - 121.7) / 46.0;
    let grid_y = (v - 121.7) / 46.0;
    let dx = (grid_x - grid_x.round()) * 46.0;
    let dy = (grid_y - grid_y.round()) * 46.0;
    color = blend(color, DOT, coverage(1.7 - dx.hypot(dy), 0.9) * 0.24);

    // Highlighter swipe behind the hash.
    let swipe = rounded_rect_distance(u, v, [512.0, 545.0], [322.0, 83.0], 80.0);
    color = blend(color, SWIPE, coverage(-swipe, 1.2) * 0.34);

    // Hand-drawn underline.
    color = blend(
        color,
        UNDERLINE,
        coverage(23.0 - polyline_distance(u, v, underline), 1.2),
    );

    // Bold hash.
    let mut hash = 0.0f32;
    for (start, end) in hash_strokes {
        hash = hash.max(coverage(23.5 - segment_distance(u, v, start, end), 1.2));
    }
    color = blend(color, HASH, hash * 0.94);

    // Paper edge, drawn on the inside of the tile.
    color = blend(color, TILE_EDGE, coverage(tile + 1.25, 0.8) * 0.9);

    [color[0], color[1], color[2], alpha]
}

fn blend(base: [f32; 3], color: [f32; 3], alpha: f32) -> [f32; 3] {
    let alpha = alpha.clamp(0.0, 1.0);
    [
        base[0] * (1.0 - alpha) + color[0] * alpha,
        base[1] * (1.0 - alpha) + color[1] * alpha,
        base[2] * (1.0 - alpha) + color[2] * alpha,
    ]
}

fn coverage(distance: f32, feather: f32) -> f32 {
    (distance / feather + 0.5).clamp(0.0, 1.0)
}

fn rounded_rect_distance(x: f32, y: f32, center: [f32; 2], half: [f32; 2], radius: f32) -> f32 {
    let qx = (x - center[0]).abs() - (half[0] - radius);
    let qy = (y - center[1]).abs() - (half[1] - radius);
    qx.max(0.0).hypot(qy.max(0.0)) + qx.max(qy).min(0.0) - radius
}

fn segment_distance(px: f32, py: f32, start: &[f32; 2], end: &[f32; 2]) -> f32 {
    let ex = end[0] - start[0];
    let ey = end[1] - start[1];
    let length_squared = ex * ex + ey * ey;
    let t = if length_squared > 0.0 {
        (((px - start[0]) * ex + (py - start[1]) * ey) / length_squared).clamp(0.0, 1.0)
    } else {
        0.0
    };
    (px - (start[0] + ex * t)).hypot(py - (start[1] + ey * t))
}

fn polyline_distance(px: f32, py: f32, points: &[[f32; 2]]) -> f32 {
    let mut nearest = f32::MAX;
    for pair in points.windows(2) {
        nearest = nearest.min(segment_distance(px, py, &pair[0], &pair[1]));
    }
    nearest
}

fn curve_points(
    start: [f32; 2],
    control1: [f32; 2],
    control2: [f32; 2],
    end: [f32; 2],
) -> Vec<[f32; 2]> {
    const STEPS: usize = 64;
    (0..=STEPS)
        .map(|step| {
            let t = step as f32 / STEPS as f32;
            let inverse = 1.0 - t;
            let weights = [
                inverse * inverse * inverse,
                3.0 * inverse * inverse * t,
                3.0 * inverse * t * t,
                t * t * t,
            ];
            [
                start[0] * weights[0]
                    + control1[0] * weights[1]
                    + control2[0] * weights[2]
                    + end[0] * weights[3],
                start[1] * weights[0]
                    + control1[1] * weights[1]
                    + control2[1] * weights[2]
                    + end[1] * weights[3],
            ]
        })
        .collect()
}
