//! Numerical plotting for function graphs.

use crate::math::{split_equation, CompiledExpr};
use crate::models::{GraphData, GraphViewport, Vec2};
use std::collections::BTreeMap;

/// A polyline in graph coordinates. Curves are split at discontinuities.
pub type Segment = Vec<Vec2>;

pub fn sample_function(
    source: &str,
    parameters: &BTreeMap<String, f64>,
    x_min: f64,
    x_max: f64,
    samples: usize,
) -> Vec<Segment> {
    let Ok(expression) = CompiledExpr::parse(source) else {
        return Vec::new();
    };
    let samples = samples.clamp(2, 20_000);
    let step = (x_max - x_min) / (samples - 1) as f64;
    let y_hint = (x_max - x_min).abs();
    let mut segments = Vec::new();
    let mut current: Segment = Vec::new();
    let mut previous: Option<(f64, f64)> = None;

    for index in 0..samples {
        let x = x_min + step * index as f64;
        let mut context = parameters.clone();
        context.insert("x".into(), x);
        let y = expression.eval(&context);

        let broken = !y.is_finite()
            || y.abs() > 1e12
            || previous.is_some_and(|(previous_x, previous_y)| {
                let jump = (y - previous_y).abs();
                let run = (x - previous_x).abs().max(1e-12);
                // A vertical asymptote looks like a near-vertical jump.
                jump > (y_hint * 20.0) && jump / run > 1e9
            });

        if broken {
            if current.len() > 1 {
                segments.push(std::mem::take(&mut current));
            } else {
                current.clear();
            }
            previous = None;
            continue;
        }
        current.push(Vec2::new(x, y));
        previous = Some((x, y));
    }
    if current.len() > 1 {
        segments.push(current);
    }
    segments
}

pub fn sample_derivative(
    source: &str,
    parameters: &BTreeMap<String, f64>,
    x_min: f64,
    x_max: f64,
    samples: usize,
) -> Vec<Segment> {
    let Ok(expression) = CompiledExpr::parse(source) else {
        return Vec::new();
    };
    let samples = samples.clamp(2, 20_000);
    let step = (x_max - x_min) / (samples - 1) as f64;
    let h = step.max(1e-7) * 0.5;
    let mut segments = Vec::new();
    let mut current: Segment = Vec::new();
    for index in 0..samples {
        let x = x_min + step * index as f64;
        let eval = |x: f64| {
            let mut context = parameters.clone();
            context.insert("x".into(), x);
            expression.eval(&context)
        };
        let y = (eval(x + h) - eval(x - h)) / (2.0 * h);
        if !y.is_finite() || y.abs() > 1e12 {
            if current.len() > 1 {
                segments.push(std::mem::take(&mut current));
            } else {
                current.clear();
            }
            continue;
        }
        current.push(Vec2::new(x, y));
    }
    if current.len() > 1 {
        segments.push(current);
    }
    segments
}

pub fn sample_parametric(
    x_source: &str,
    y_source: &str,
    parameters: &BTreeMap<String, f64>,
    t_min: f64,
    t_max: f64,
    samples: usize,
) -> Vec<Segment> {
    let (Ok(x_expr), Ok(y_expr)) = (CompiledExpr::parse(x_source), CompiledExpr::parse(y_source)) else {
        return Vec::new();
    };
    if !t_min.is_finite() || !t_max.is_finite() || t_max <= t_min {
        return Vec::new();
    }
    let samples = samples.clamp(2, 20_000);
    let step = (t_max - t_min) / (samples - 1) as f64;
    let mut segments = Vec::new();
    let mut current = Vec::new();
    for index in 0..samples {
        let t = t_min + step * index as f64;
        let mut context = parameters.clone();
        context.insert("t".into(), t);
        context.insert("x".into(), t);
        let x = x_expr.eval(&context);
        let y = y_expr.eval(&context);
        if !x.is_finite() || !y.is_finite() || x.abs() > 1e10 || y.abs() > 1e10 {
            if current.len() > 1 {
                segments.push(std::mem::take(&mut current));
            } else {
                current.clear();
            }
            continue;
        }
        current.push(Vec2::new(x, y));
    }
    if current.len() > 1 {
        segments.push(current);
    }
    segments
}

pub fn sample_polar(
    source: &str,
    parameters: &BTreeMap<String, f64>,
    theta_min: f64,
    theta_max: f64,
    samples: usize,
) -> Vec<Segment> {
    let Ok(expression) = CompiledExpr::parse(source) else {
        return Vec::new();
    };
    if !theta_min.is_finite() || !theta_max.is_finite() || theta_max <= theta_min {
        return Vec::new();
    }
    let samples = samples.clamp(2, 20_000);
    let step = (theta_max - theta_min) / (samples - 1) as f64;
    let mut segments = Vec::new();
    let mut current = Vec::new();
    for index in 0..samples {
        let theta = theta_min + step * index as f64;
        let mut context = parameters.clone();
        context.insert("x".into(), theta);
        context.insert("theta".into(), theta);
        let r = expression.eval(&context);
        let x = r * theta.cos();
        let y = r * theta.sin();
        if !x.is_finite() || !y.is_finite() || x.abs() > 1e10 || y.abs() > 1e10 {
            if current.len() > 1 {
                segments.push(std::mem::take(&mut current));
            } else {
                current.clear();
            }
            continue;
        }
        current.push(Vec2::new(x, y));
    }
    if current.len() > 1 {
        segments.push(current);
    }
    segments
}

/// Marching squares over an implicit relation, returned as line segments.
pub fn implicit_segments(
    equation: &str,
    parameters: &BTreeMap<String, f64>,
    viewport: GraphViewport,
    resolution: usize,
) -> Vec<[Vec2; 2]> {
    let Some((left, right)) = split_equation(equation) else {
        return Vec::new();
    };
    let (Ok(left), Ok(right)) = (CompiledExpr::parse(left), CompiledExpr::parse(right)) else {
        return Vec::new();
    };
    let resolution = resolution.clamp(8, 240);
    let viewport = viewport.normalized();
    let dx = viewport.x_span() / resolution as f64;
    let dy = viewport.y_span() / resolution as f64;
    let residual = |x: f64, y: f64| {
        let mut context = parameters.clone();
        context.insert("x".into(), x);
        context.insert("y".into(), y);
        left.eval(&context) - right.eval(&context)
    };

    let mut values = vec![0.0; (resolution + 1) * (resolution + 1)];
    for row in 0..=resolution {
        for column in 0..=resolution {
            let x = viewport.x_min + dx * column as f64;
            let y = viewport.y_max - dy * row as f64;
            values[row * (resolution + 1) + column] = residual(x, y);
        }
    }
    let point = |column: usize, row: usize| {
        Vec2::new(
            viewport.x_min + dx * column as f64,
            viewport.y_max - dy * row as f64,
        )
    };
    let interpolate = |a: Vec2, b: Vec2, va: f64, vb: f64| {
        let denominator = va - vb;
        let t = if denominator.abs() < 1e-15 { 0.5 } else { (va / denominator).clamp(0.0, 1.0) };
        Vec2::new(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
    };

    let mut segments = Vec::new();
    for row in 0..resolution {
        for column in 0..resolution {
            let v00 = values[row * (resolution + 1) + column];
            let v10 = values[row * (resolution + 1) + column + 1];
            let v01 = values[(row + 1) * (resolution + 1) + column];
            let v11 = values[(row + 1) * (resolution + 1) + column + 1];
            if ![v00, v10, v01, v11].iter().all(|v| v.is_finite()) {
                continue;
            }
            let p00 = point(column, row);
            let p10 = point(column + 1, row);
            let p01 = point(column, row + 1);
            let p11 = point(column + 1, row + 1);
            let mut crossings = Vec::new();
            if (v00 < 0.0) != (v10 < 0.0) {
                crossings.push(interpolate(p00, p10, v00, v10));
            }
            if (v10 < 0.0) != (v11 < 0.0) {
                crossings.push(interpolate(p10, p11, v10, v11));
            }
            if (v11 < 0.0) != (v01 < 0.0) {
                crossings.push(interpolate(p11, p01, v11, v01));
            }
            if (v01 < 0.0) != (v00 < 0.0) {
                crossings.push(interpolate(p01, p00, v01, v00));
            }
            match crossings.len() {
                2 => segments.push([crossings[0], crossings[1]]),
                4 => {
                    segments.push([crossings[0], crossings[1]]);
                    segments.push([crossings[2], crossings[3]]);
                }
                _ => {}
            }
        }
    }
    segments
}

#[derive(Clone, Debug, PartialEq)]
pub enum KeyPointKind {
    Root,
    Intersection,
    Minimum,
    Maximum,
}

#[derive(Clone, Debug, PartialEq)]
pub struct KeyPoint {
    pub kind: KeyPointKind,
    pub point: Vec2,
    pub label: String,
}

/// Finds roots for every visible function and intersections between pairs.
pub fn key_points(data: &GraphData) -> Vec<KeyPoint> {
    let viewport = data.viewport.normalized();
    let parameters = data.parameter_values();
    let functions: Vec<&crate::models::GraphFunction> =
        data.visible_functions().filter(|f| CompiledExpr::parse(&f.expression).is_ok()).collect();
    let mut points = Vec::new();
    let samples = 600;
    let step = viewport.x_span() / samples as f64;

    for function in &functions {
        let Ok(expression) = CompiledExpr::parse(&function.expression) else { continue };
        let eval = |x: f64| {
            let mut context = parameters.clone();
            context.insert("x".into(), x);
            expression.eval(&context)
        };
        let mut previous = eval(viewport.x_min);
        for index in 1..=samples {
            let x = viewport.x_min + step * index as f64;
            let value = eval(x);
            if value == 0.0 && previous.is_finite() {
                points.push(KeyPoint {
                    kind: KeyPointKind::Root,
                    point: Vec2::new(x, 0.0),
                    label: format!("{} root", function.display_label()),
                });
            } else if previous.is_finite() && value.is_finite() && previous != 0.0
                && previous.signum() != value.signum()
            {
                if let Some(root) = bisect(&eval, x - step, x, 60) {
                    points.push(KeyPoint {
                        kind: KeyPointKind::Root,
                        point: Vec2::new(root, eval(root)),
                        label: format!("{} root", function.display_label()),
                    });
                }
            }
            previous = value;
            if points.len() > 60 {
                break;
            }
        }
    }

    for left_index in 0..functions.len() {
        for right_index in left_index + 1..functions.len() {
            let (Ok(left), Ok(right)) = (
                CompiledExpr::parse(&functions[left_index].expression),
                CompiledExpr::parse(&functions[right_index].expression),
            ) else {
                continue;
            };
            let difference = |x: f64| {
                let mut context = parameters.clone();
                context.insert("x".into(), x);
                left.eval(&context) - right.eval(&context)
            };
            let mut previous = difference(viewport.x_min);
            for index in 1..=samples {
                let x = viewport.x_min + step * index as f64;
                let value = difference(x);
                let exact = value == 0.0 && previous.is_finite();
                if exact
                    || (previous.is_finite()
                        && value.is_finite()
                        && previous != 0.0
                        && previous.signum() != value.signum())
                {
                    let root = if exact { Some(x) } else { bisect(&difference, x - step, x, 60) };
                    if let Some(root) = root {
                        let mut context = parameters.clone();
                        context.insert("x".into(), root);
                        points.push(KeyPoint {
                            kind: KeyPointKind::Intersection,
                            point: Vec2::new(root, left.eval(&context)),
                            label: format!(
                                "{} ∩ {}",
                                functions[left_index].display_label(),
                                functions[right_index].display_label()
                            ),
                        });
                    }
                }
                previous = value;
                if points.len() > 100 {
                    break;
                }
            }
        }
    }
    points
}

fn bisect<F: Fn(f64) -> f64>(function: &F, mut low: f64, mut high: f64, iterations: usize) -> Option<f64> {
    let mut low_value = function(low);
    let high_value = function(high);
    if !low_value.is_finite() || !high_value.is_finite() {
        return None;
    }
    if low_value == 0.0 {
        return Some(low);
    }
    if high_value == 0.0 {
        return Some(high);
    }
    if low_value.signum() == high_value.signum() {
        return None;
    }
    for _ in 0..iterations {
        let middle = (low + high) / 2.0;
        let value = function(middle);
        if !value.is_finite() {
            return None;
        }
        if value == 0.0 {
            return Some(middle);
        }
        if low_value.signum() != value.signum() {
            high = middle;
        } else {
            low = middle;
            low_value = value;
        }
    }
    Some((low + high) / 2.0)
}

/// Round axis values (1, 2 or 5 times a power of ten).
pub fn nice_ticks(min: f64, max: f64, target: usize) -> Vec<f64> {
    if !min.is_finite() || !max.is_finite() || max <= min || target == 0 {
        return Vec::new();
    }
    let raw = (max - min) / target as f64;
    let magnitude = 10f64.powf(raw.log10().floor());
    let residual = raw / magnitude;
    let step = if residual <= 1.5 {
        magnitude
    } else if residual <= 3.5 {
        2.0 * magnitude
    } else if residual <= 7.5 {
        5.0 * magnitude
    } else {
        10.0 * magnitude
    };
    let start = (min / step).ceil() * step;
    let mut ticks = Vec::new();
    let mut value = start;
    let mut guard = 0;
    while value <= max + step * 1e-9 && guard < 1000 {
        ticks.push(if value.abs() < step * 1e-9 { 0.0 } else { value });
        value += step;
        guard += 1;
    }
    ticks
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn samples_a_parabola() {
        let segments = sample_function("x^2", &BTreeMap::new(), -2.0, 2.0, 41);
        assert_eq!(segments.len(), 1);
        assert!(segments[0].len() >= 40);
        let max = segments[0].iter().map(|p| p.y).fold(f64::MIN, f64::max);
        assert!((max - 4.0).abs() < 1e-9);
    }

    #[test]
    fn breaks_at_asymptote() {
        let segments = sample_function("1/x", &BTreeMap::new(), -1.0, 1.0, 401);
        assert!(segments.len() >= 2, "expected a break at zero");
    }

    #[test]
    fn finds_roots_and_intersections() {
        let mut data = GraphData::starter();
        data.functions = vec![
            crate::models::GraphFunction {
                label: "f".into(),
                expression: "x^2 - 4".into(),
                ..Default::default()
            },
            crate::models::GraphFunction {
                label: "g".into(),
                expression: "x".into(),
                ..Default::default()
            },
        ];
        data.viewport = GraphViewport { x_min: -4.0, x_max: 4.0, y_min: -5.0, y_max: 8.0 };
        let points = key_points(&data);
        assert!(points.iter().any(|p| p.kind == KeyPointKind::Root && (p.point.x - 2.0).abs() < 1e-3));
        assert!(points.iter().any(|p| p.kind == KeyPointKind::Intersection));
    }

    #[test]
    fn implicit_circle_has_segments() {
        let segments = implicit_segments(
            "x^2 + y^2 = 25",
            &BTreeMap::new(),
            GraphViewport { x_min: -6.0, x_max: 6.0, y_min: -6.0, y_max: 6.0 },
            64,
        );
        assert!(segments.len() > 40);
    }

    #[test]
    fn ticks_are_round() {
        let ticks = nice_ticks(-1.0, 1.0, 4);
        assert_eq!(ticks, vec![-1.0, -0.5, 0.0, 0.5, 1.0]);
    }

    #[test]
    fn parametric_unit_circle() {
        let segments = sample_parametric("cos(t)", "sin(t)", &BTreeMap::new(), 0.0, std::f64::consts::TAU, 64);
        assert_eq!(segments.len(), 1);
        let max = segments[0].iter().map(|p| p.x).fold(f64::MIN, f64::max);
        assert!((max - 1.0).abs() < 1e-2);
    }
}
