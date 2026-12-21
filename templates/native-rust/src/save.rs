//! Guardado `clave=valor` en texto plano, atómico y fail-closed.
//!
//! Mismo formato que la plantilla LÖVE para que saves y controles sean
//! intercambiables entre stacks:
//!
//! ```text
//! best=120
//! controls.a=1
//! name=s:r36s
//! ```
//!
//! Reglas de seguridad:
//! - Fichero > [`MAX_BYTES`] o con más de [`MAX_LINES`] líneas → se ignora entero.
//! - Líneas inválidas se descartan (nunca ejecutan código).
//! - Claves allowlist `[A-Za-z0-9_.]{1,64}`.
//! - Escritura tmp + rename en el mismo directorio; nunca se escribe fuera del
//!   directorio del save.

use std::collections::BTreeMap;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};

/// Tamaño máximo aceptado del fichero de guardado.
pub const MAX_BYTES: usize = 16 * 1024;
/// Número máximo de líneas procesadas.
pub const MAX_LINES: usize = 256;
/// Longitud máxima de una clave.
pub const MAX_KEY_LEN: usize = 64;
/// Longitud máxima de un valor de texto.
pub const MAX_TEXT_LEN: usize = 512;

/// Valor tipado admitido en el save.
#[derive(Debug, Clone, PartialEq)]
pub enum Value {
    Number(f64),
    Bool(bool),
    Text(String),
}

/// Error de escritura del save. No incluye datos del usuario.
#[derive(Debug)]
pub enum SaveError {
    Io(std::io::Error),
    InvalidKey,
}

impl std::fmt::Display for SaveError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            SaveError::Io(err) => write!(f, "error de E/S: {err}"),
            SaveError::InvalidKey => write!(f, "clave o valor inválido"),
        }
    }
}

impl std::error::Error for SaveError {}

/// Clave válida: 1..=64 caracteres ASCII alfanuméricos, `_` o `.`.
pub fn is_valid_key(key: &str) -> bool {
    let bytes = key.as_bytes();
    !bytes.is_empty()
        && bytes.len() <= MAX_KEY_LEN
        && bytes
            .iter()
            .all(|b| b.is_ascii_alphanumeric() || *b == b'_' || *b == b'.')
}

/// Texto válido para guardar: sin controles, sin `=` y ≤ [`MAX_TEXT_LEN`] bytes.
fn is_valid_text(text: &str) -> bool {
    text.len() <= MAX_TEXT_LEN
        && !text
            .chars()
            .any(|c| c.is_control() || c == '=' || c == '\u{7f}')
}

fn encode_value(value: &Value) -> Option<String> {
    match value {
        Value::Number(n) if n.is_finite() => Some(n.to_string()),
        Value::Number(_) => None,
        Value::Bool(b) => Some(if *b { "true" } else { "false" }.to_string()),
        Value::Text(text) if is_valid_text(text) => Some(format!("s:{text}")),
        Value::Text(_) => None,
    }
}

fn decode_value(raw: &str) -> Option<Value> {
    match raw {
        "true" => Some(Value::Bool(true)),
        "false" => Some(Value::Bool(false)),
        _ => {
            if let Some(text) = raw.strip_prefix("s:") {
                if is_valid_text(text) {
                    return Some(Value::Text(text.to_string()));
                }
                return None;
            }
            let number: f64 = raw.parse().ok()?;
            if number.is_finite() {
                Some(Value::Number(number))
            } else {
                None
            }
        }
    }
}

/// Ruta por defecto: `$XDG_DATA_HOME/r36s-native-template/save.txt`.
///
/// `XDG_DATA_HOME` solo se acepta si es absoluto; si no, se cae a
/// `$HOME/.local/share` y, en último caso, al directorio actual.
pub fn default_save_path() -> PathBuf {
    let base = std::env::var_os("XDG_DATA_HOME")
        .map(PathBuf::from)
        .filter(|path| path.is_absolute())
        .or_else(|| {
            std::env::var_os("HOME")
                .map(PathBuf::from)
                .filter(|path| path.is_absolute())
                .map(|home| home.join(".local").join("share"))
        })
        .unwrap_or_else(|| PathBuf::from("."));
    base.join("r36s-native-template").join("save.txt")
}

/// Save en memoria respaldado por un fichero `clave=valor`.
#[derive(Debug, Clone)]
pub struct Save {
    path: PathBuf,
    values: BTreeMap<String, Value>,
    dirty: bool,
}

impl Save {
    /// Carga el save. Si no existe o es inválido devuelve un save vacío.
    pub fn load(path: impl Into<PathBuf>) -> Self {
        let mut save = Save {
            path: path.into(),
            values: BTreeMap::new(),
            dirty: false,
        };
        save.reload();
        save
    }

    fn reload(&mut self) {
        self.values.clear();
        let Ok(metadata) = fs::metadata(&self.path) else {
            return;
        };
        if !metadata.is_file() || metadata.len() > MAX_BYTES as u64 {
            return;
        }
        let Ok(data) = fs::read_to_string(&self.path) else {
            return;
        };
        if data.len() > MAX_BYTES {
            return;
        }
        for line in data.lines().take(MAX_LINES) {
            let line = line.trim();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            let Some((key, raw)) = line.split_once('=') else {
                continue;
            };
            if !is_valid_key(key) {
                continue;
            }
            if let Some(value) = decode_value(raw) {
                self.values.insert(key.to_string(), value);
            }
        }
    }

    /// Devuelve el valor tipado de una clave.
    pub fn get(&self, key: &str) -> Option<&Value> {
        if !is_valid_key(key) {
            return None;
        }
        self.values.get(key)
    }

    /// Devuelve un número finito.
    pub fn get_f64(&self, key: &str) -> Option<f64> {
        match self.get(key) {
            Some(Value::Number(n)) => Some(*n),
            _ => None,
        }
    }

    /// Devuelve un texto.
    pub fn get_text(&self, key: &str) -> Option<&str> {
        match self.get(key) {
            Some(Value::Text(text)) => Some(text.as_str()),
            _ => None,
        }
    }

    /// Fija un valor. Devuelve `false` sin modificar nada si clave o valor son inválidos.
    pub fn set(&mut self, key: &str, value: Value) -> bool {
        if !is_valid_key(key) || encode_value(&value).is_none() {
            return false;
        }
        self.values.insert(key.to_string(), value);
        self.dirty = true;
        true
    }

    /// Fija un número finito.
    pub fn set_number(&mut self, key: &str, value: f64) -> bool {
        self.set(key, Value::Number(value))
    }

    /// Fija un booleano.
    pub fn set_bool(&mut self, key: &str, value: bool) -> bool {
        self.set(key, Value::Bool(value))
    }

    /// Fija un texto.
    pub fn set_text(&mut self, key: &str, value: &str) -> bool {
        self.set(key, Value::Text(value.to_string()))
    }

    /// Hay cambios sin persistir.
    pub fn is_dirty(&self) -> bool {
        self.dirty
    }

    /// Ruta del fichero de guardado.
    pub fn path(&self) -> &Path {
        &self.path
    }

    /// Serializa el contenido de forma determinista.
    pub fn serialize(&self) -> String {
        let mut out = String::new();
        for (key, value) in &self.values {
            if let Some(encoded) = encode_value(value) {
                out.push_str(key);
                out.push('=');
                out.push_str(&encoded);
                out.push('\n');
            }
        }
        out
    }

    /// Persiste de forma atómica (tmp + rename) en el mismo directorio.
    ///
    /// Si el rename sobre fichero existente falla (Windows), se borra el destino
    /// y se reintenta; en Linux/POSIX el rename es atómico y reemplaza.
    pub fn flush(&mut self) -> Result<(), SaveError> {
        if !self.dirty && self.path.exists() {
            return Ok(());
        }
        let content = self.serialize();
        if content.len() > MAX_BYTES {
            return Err(SaveError::InvalidKey);
        }
        if let Some(parent) = self.path.parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent).map_err(SaveError::Io)?;
            }
        }
        let mut tmp_name = self.path.as_os_str().to_os_string();
        tmp_name.push(".tmp");
        let tmp_path = PathBuf::from(tmp_name);
        {
            let mut file = fs::File::create(&tmp_path).map_err(SaveError::Io)?;
            file.write_all(content.as_bytes()).map_err(SaveError::Io)?;
            file.sync_all().map_err(SaveError::Io)?;
        }
        if fs::rename(&tmp_path, &self.path).is_err() {
            // Fallback Windows: rename no reemplaza un destino existente.
            if self.path.exists() {
                fs::remove_file(&self.path).map_err(SaveError::Io)?;
            }
            fs::rename(&tmp_path, &self.path).map_err(SaveError::Io)?;
        }
        self.dirty = false;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicU32, Ordering};

    static COUNTER: AtomicU32 = AtomicU32::new(0);

    fn temp_path(tag: &str) -> PathBuf {
        let id = COUNTER.fetch_add(1, Ordering::SeqCst);
        let dir = std::env::temp_dir().join(format!(
            "r36s-native-test-{}-{}-{}",
            std::process::id(),
            id,
            tag
        ));
        fs::create_dir_all(&dir).expect("crear dir temporal");
        dir.join("save.txt")
    }

    #[test]
    fn roundtrip_tipos_y_formato() {
        let path = temp_path("roundtrip");
        let mut save = Save::load(&path);
        assert!(save.set_number("best", 120.0));
        assert!(save.set_bool("seen_intro", true));
        assert!(save.set_text("name", "r36s"));
        assert!(save.flush().is_ok());

        let raw = fs::read_to_string(&path).expect("leer save");
        assert_eq!(raw, "best=120\nname=s:r36s\nseen_intro=true\n");

        let loaded = Save::load(&path);
        assert_eq!(loaded.get_f64("best"), Some(120.0));
        assert_eq!(loaded.get_text("name"), Some("r36s"));
        assert_eq!(loaded.get("seen_intro"), Some(&Value::Bool(true)));
        let _ = fs::remove_dir_all(path.parent().unwrap());
    }

    #[test]
    fn rechaza_clave_invalida_y_valores_peligrosos() {
        let mut save = Save::load(temp_path("invalid"));
        assert!(!save.set("", Value::Number(1.0)));
        assert!(!save.set("a=b", Value::Number(1.0)));
        assert!(!save.set("a\nb", Value::Number(1.0)));
        assert!(!save.set("x", Value::Number(f64::NAN)));
        assert!(!save.set("x", Value::Number(f64::INFINITY)));
        assert!(!save.set("x", Value::Text("linea\nnueva".into())));
        assert!(!save.set("x", Value::Text("a=b".into())));
        assert!(!save.set("x", Value::Text("x".repeat(MAX_TEXT_LEN + 1))));
        assert!(!save.is_dirty());
        assert!(save.get("a=b").is_none());
    }

    #[test]
    fn lineas_corruptas_se_descartan_sin_ejecutar_nada() {
        let path = temp_path("corrupt");
        fs::write(
            &path,
            "# comentario\nbest=7\nbasura sin igual\nmal key=1\nnan=NaN\ninf=inf\ns=1\nx=os.execute('rm')\n",
        )
        .unwrap();
        let save = Save::load(&path);
        assert_eq!(save.get_f64("best"), Some(7.0));
        assert!(save.get("basura sin igual").is_none());
        assert!(save.get("x").is_none());
        assert!(save.get("s").is_some());
        let _ = fs::remove_dir_all(path.parent().unwrap());
    }

    #[test]
    fn fichero_demasiado_grande_se_ignora_entero() {
        let path = temp_path("big");
        let mut data = String::from("best=1\n");
        while data.len() <= MAX_BYTES {
            data.push_str("# relleno\n");
        }
        fs::write(&path, data).unwrap();
        let save = Save::load(&path);
        assert_eq!(save.get_f64("best"), None);
        let _ = fs::remove_dir_all(path.parent().unwrap());
    }

    #[test]
    fn flush_es_idempotente_y_no_deja_tmp() {
        let path = temp_path("atomic");
        let mut save = Save::load(&path);
        assert!(save.set_number("best", 3.0));
        assert!(save.flush().is_ok());
        assert!(!save.is_dirty());
        assert!(save.flush().is_ok());
        let mut tmp = path.as_os_str().to_os_string();
        tmp.push(".tmp");
        assert!(!PathBuf::from(tmp).exists());
        assert_eq!(Save::load(&path).get_f64("best"), Some(3.0));
        let _ = fs::remove_dir_all(path.parent().unwrap());
    }

    #[test]
    fn save_inexistente_es_vacio() {
        let save = Save::load(temp_path("missing"));
        assert_eq!(save.get_f64("best"), None);
        assert!(!save.is_dirty());
    }
}
