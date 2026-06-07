-- =======================================================
-- SCHEMA: Mero Lindo SaaS
-- RDBMS: PostgreSQL
-- =======================================================

-- 1. EXTENSIONES
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- 2. ENUMS
CREATE TYPE rol_usuario AS ENUM ('cliente', 'admin', 'superadmin');
CREATE TYPE estado_reserva AS ENUM ('pendiente', 'confirmada', 'completada', 'cancelada', 'reprogramada');
CREATE TYPE estado_pago AS ENUM ('pendiente', 'pagado', 'reembolsado', 'fallido');
CREATE TYPE metodo_pago AS ENUM ('efectivo', 'tarjeta_credito', 'transferencia', 'pasarela_online');

-- 3. TABLA: configuracion (Global Settings)
CREATE TABLE configuracion (
    id SERIAL PRIMARY KEY,
    clave VARCHAR(100) UNIQUE NOT NULL,
    valor JSONB NOT NULL,
    descripcion TEXT,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

-- 4. TABLA: usuarios
CREATE TABLE usuarios (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    rol rol_usuario DEFAULT 'cliente',
    nombre_completo VARCHAR(150) NOT NULL,
    email VARCHAR(255) UNIQUE NOT NULL,
    telefono VARCHAR(20),
    password_hash VARCHAR(255) NOT NULL, -- Para Auth tradicional (Si no usa proveedor externo)
    foto_perfil TEXT,
    activo BOOLEAN DEFAULT true,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

-- 5. TABLA: profesionales
CREATE TABLE profesionales (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    usuario_id UUID REFERENCES usuarios(id) ON DELETE CASCADE,
    especialidad VARCHAR(150) NOT NULL,
    experiencia VARCHAR(100),
    descripcion TEXT,
    calificacion_promedio DECIMAL(3,2) DEFAULT 5.00,
    total_resenas INTEGER DEFAULT 0,
    activo BOOLEAN DEFAULT true,
    horario_laboral JSONB, -- Estructura: {"lunes": {"inicio": "09:00", "fin": "18:00"}, ...}
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

-- 6. TABLA: servicios
CREATE TABLE servicios (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    nombre VARCHAR(150) NOT NULL,
    descripcion TEXT NOT NULL,
    precio DECIMAL(10,2) NOT NULL CHECK (precio >= 0),
    duracion_minutos INTEGER NOT NULL CHECK (duracion_minutos > 0),
    imagen_url TEXT,
    activo BOOLEAN DEFAULT true,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

-- 7. TABLA: servicio_profesional (Relación Muchos a Muchos - Qué profesional hace qué servicio)
CREATE TABLE servicio_profesional (
    servicio_id UUID REFERENCES servicios(id) ON DELETE CASCADE,
    profesional_id UUID REFERENCES profesionales(id) ON DELETE CASCADE,
    PRIMARY KEY (servicio_id, profesional_id)
);

-- 8. TABLA: reservas
CREATE TABLE reservas (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    codigo_reserva VARCHAR(10) UNIQUE NOT NULL,
    cliente_id UUID REFERENCES usuarios(id) ON DELETE RESTRICT,
    profesional_id UUID REFERENCES profesionales(id) ON DELETE RESTRICT,
    servicio_id UUID REFERENCES servicios(id) ON DELETE RESTRICT,
    fecha_reserva DATE NOT NULL,
    hora_inicio TIME NOT NULL,
    hora_fin TIME NOT NULL,
    estado estado_reserva DEFAULT 'pendiente',
    direccion_servicio TEXT NOT NULL,
    observaciones TEXT,
    precio_final DECIMAL(10,2) NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_fechas CHECK (hora_fin > hora_inicio)
);

-- 9. TABLA: pagos
CREATE TABLE pagos (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    reserva_id UUID REFERENCES reservas(id) ON DELETE CASCADE,
    monto DECIMAL(10,2) NOT NULL,
    metodo metodo_pago NOT NULL,
    estado estado_pago DEFAULT 'pendiente',
    referencia_transaccion VARCHAR(255),
    fecha_pago TIMESTAMP WITH TIME ZONE,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

-- 10. TABLA: notificaciones
CREATE TABLE notificaciones (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    usuario_id UUID REFERENCES usuarios(id) ON DELETE CASCADE,
    titulo VARCHAR(150) NOT NULL,
    mensaje TEXT NOT NULL,
    leida BOOLEAN DEFAULT false,
    tipo VARCHAR(50) DEFAULT 'sistema',
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

-- 11. TABLA: estadisticas (Materialized View para KPIs Rápidos del Dashboard)
CREATE MATERIALIZED VIEW mv_estadisticas_diarias AS
SELECT 
    DATE(r.created_at) as fecha,
    COUNT(r.id) as total_reservas,
    SUM(p.monto) FILTER (WHERE p.estado = 'pagado') as ingresos_totales,
    COUNT(DISTINCT r.cliente_id) as clientes_unicos
FROM reservas r
LEFT JOIN pagos p ON r.id = p.reserva_id
GROUP BY DATE(r.created_at);

-- INDICES PARA OPTIMIZACIÓN (Búsquedas rápidas en el dashboard)
CREATE INDEX idx_reservas_fechas ON reservas(fecha_reserva, hora_inicio);
CREATE INDEX idx_reservas_cliente ON reservas(cliente_id);
CREATE INDEX idx_reservas_profesional ON reservas(profesional_id);
CREATE INDEX idx_usuarios_email ON usuarios(email);

-- FUNCIÓN: Auto-actualizar updated_at
CREATE OR REPLACE FUNCTION update_modified_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$ language 'plpgsql';

-- TRIGGERS
CREATE TRIGGER update_usuario_modtime BEFORE UPDATE ON usuarios FOR EACH ROW EXECUTE PROCEDURE update_modified_column();
CREATE TRIGGER update_reserva_modtime BEFORE UPDATE ON reservas FOR EACH ROW EXECUTE PROCEDURE update_modified_column();