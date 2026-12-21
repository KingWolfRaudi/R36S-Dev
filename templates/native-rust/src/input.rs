//! Lógica pura de input: acciones lógicas, deadzone y vector de movimiento.
//!
//! Sin dependencias de SDL2 para poder testear en host. La lectura real del
//! teclado/mando (GameController de SDL2) está en `main.rs`.

/// Deadzone inicial: 64/1800 ≈ 0.0356, redondeado al alza.
pub const DEADZONE: f32 = 0.04;

/// Acciones lógicas mínimas de la plantilla. Un juego real amplía esta lista.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Action {
    A,
    B,
    X,
    Y,
    Start,
    Select,
    Fn,
}

impl Action {
    /// Orden estable para serializar bindings.
    pub const ALL: [Action; 7] = [
        Action::A,
        Action::B,
        Action::X,
        Action::Y,
        Action::Start,
        Action::Select,
        Action::Fn,
    ];

    /// Clave usada en el fichero de guardado (`controls.<key>`).
    pub const fn key(self) -> &'static str {
        match self {
            Action::A => "a",
            Action::B => "b",
            Action::X => "x",
            Action::Y => "y",
            Action::Start => "start",
            Action::Select => "select",
            Action::Fn => "fn",
        }
    }

    /// Etiqueta visible para prompts de calibración.
    pub const fn label(self) -> &'static str {
        match self {
            Action::A => "A",
            Action::B => "B",
            Action::X => "X",
            Action::Y => "Y",
            Action::Start => "START",
            Action::Select => "SELECT",
            Action::Fn => "FN",
        }
    }

    /// Índice estable 0..ACTIONS.len().
    pub const fn index(self) -> usize {
        match self {
            Action::A => 0,
            Action::B => 1,
            Action::X => 2,
            Action::Y => 3,
            Action::Start => 4,
            Action::Select => 5,
            Action::Fn => 6,
        }
    }

    /// Inverso de [`Action::key`]. Rechaza cualquier clave desconocida.
    pub fn from_key(key: &str) -> Option<Action> {
        Action::ALL.iter().copied().find(|action| action.key() == key)
    }
}

/// Normaliza un eje crudo en `[-1, 1]` aplicando deadzone y reescalando.
///
/// - Valores no finitos (NaN/inf) → 0 (fail-closed).
/// - `raw` fuera de rango se recorta a `[-1, 1]`.
/// - `deadzone` se recorta a `[0, 0.95]` para no dividir por cero.
/// - Dentro de la deadzone → 0 exacto.
pub fn normalize_axis(raw: f32, deadzone: f32) -> f32 {
    if !raw.is_finite() || !deadzone.is_finite() {
        return 0.0;
    }
    let dz = deadzone.clamp(0.0, 0.95);
    let value = raw.clamp(-1.0, 1.0);
    let magnitude = value.abs();
    if magnitude < dz {
        return 0.0;
    }
    let scaled = ((magnitude - dz) / (1.0 - dz)).min(1.0);
    if value < 0.0 {
        -scaled
    } else {
        scaled
    }
}

/// Limita la magnitud del vector de movimiento a 1 (diagonal no más rápida).
/// Entradas no finitas → vector cero.
pub fn clamp_vector(x: f32, y: f32) -> (f32, f32) {
    if !x.is_finite() || !y.is_finite() {
        return (0.0, 0.0);
    }
    let length = (x * x + y * y).sqrt();
    if length > 1.0 && length.is_finite() {
        (x / length, y / length)
    } else {
        (x, y)
    }
}

/// Convierte un vector de input (x derecha, y **abajo**, como SDL/teclado) en
/// desplazamiento para NDC de OpenGL (x derecha, y **arriba**).
///
/// Sin esto, stick arriba / D-pad arriba / tecla arriba mueven el objeto hacia
/// abajo en pantalla (regresión detectada en la prueba física de F1).
pub fn ndc_delta(x: f32, y: f32, speed: f32, dt: f32) -> (f32, f32) {
    if !x.is_finite() || !y.is_finite() || !speed.is_finite() || !dt.is_finite() {
        return (0.0, 0.0);
    }
    (x * speed * dt, -y * speed * dt)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn deadzone_centro_es_cero() {
        assert_eq!(normalize_axis(0.0, DEADZONE), 0.0);
        assert_eq!(normalize_axis(0.039, DEADZONE), 0.0);
        assert_eq!(normalize_axis(-0.039, DEADZONE), 0.0);
    }

    #[test]
    fn deadzone_reescala_y_conserva_signo() {
        let pos = normalize_axis(0.52, 0.04);
        assert!((pos - 0.5).abs() < 1e-5, "pos={pos}");
        let neg = normalize_axis(-0.52, 0.04);
        assert!((neg + 0.5).abs() < 1e-5, "neg={neg}");
    }

    #[test]
    fn extremos_y_fuera_de_rango_se_recortan() {
        assert_eq!(normalize_axis(1.0, DEADZONE), 1.0);
        assert_eq!(normalize_axis(-1.0, DEADZONE), -1.0);
        assert_eq!(normalize_axis(1.5, DEADZONE), 1.0);
        assert_eq!(normalize_axis(-9.0, DEADZONE), -1.0);
    }

    #[test]
    fn valores_no_finitos_o_deadzone_invalida_no_paniquean() {
        assert_eq!(normalize_axis(f32::NAN, DEADZONE), 0.0);
        assert_eq!(normalize_axis(f32::INFINITY, DEADZONE), 0.0);
        assert_eq!(normalize_axis(f32::NEG_INFINITY, DEADZONE), 0.0);
        assert_eq!(normalize_axis(0.0, 1.0), 0.0);
        assert_eq!(normalize_axis(-1.0, -3.0), -1.0);
        assert_eq!(normalize_axis(0.5, f32::NAN), 0.0);
    }

    #[test]
    fn vector_diagonal_se_normaliza() {
        let (x, y) = clamp_vector(1.0, 1.0);
        let len = (x * x + y * y).sqrt();
        assert!((len - 1.0).abs() < 1e-5, "len={len}");
        assert!((x - y).abs() < 1e-6);
    }

    #[test]
    fn vector_dentro_del_circulo_no_cambia() {
        assert_eq!(clamp_vector(0.3, -0.4), (0.3, -0.4));
        assert_eq!(clamp_vector(0.0, 0.0), (0.0, 0.0));
    }

    #[test]
    fn vector_no_finito_es_cero() {
        assert_eq!(clamp_vector(f32::NAN, 1.0), (0.0, 0.0));
        assert_eq!(clamp_vector(1.0, f32::INFINITY), (0.0, 0.0));
    }

    #[test]
    fn ndc_invierte_y_respeta_x() {
        // Stick/D-pad arriba → y de entrada -1 → NDC +1 (arriba en pantalla).
        assert_eq!(ndc_delta(0.0, -1.0, 2.0, 0.5), (0.0, 1.0));
        // Stick/D-pad abajo → NDC -1.
        assert_eq!(ndc_delta(0.0, 1.0, 2.0, 0.5), (0.0, -1.0));
        // Derecha no cambia de signo; izquierda tampoco.
        assert_eq!(ndc_delta(1.0, 0.0, 2.0, 0.5), (1.0, 0.0));
        assert_eq!(ndc_delta(-1.0, 0.0, 2.0, 0.5), (-1.0, 0.0));
    }

    #[test]
    fn ndc_no_finito_es_cero() {
        assert_eq!(ndc_delta(f32::NAN, 0.0, 1.0, 1.0), (0.0, 0.0));
        assert_eq!(ndc_delta(0.0, 1.0, f32::INFINITY, 1.0), (0.0, 0.0));
    }

    #[test]
    fn acciones_ida_y_vuelta() {
        for action in Action::ALL {
            assert_eq!(Action::from_key(action.key()), Some(action));
            assert_eq!(Action::ALL[action.index()], action);
            assert!(!action.label().is_empty());
        }
        assert_eq!(Action::from_key("nope"), None);
        assert_eq!(Action::from_key(""), None);
    }
}
