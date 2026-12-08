import Foundation

struct TailwindShades {
    let shade50: String
    let shade100: String
    let shade200: String
    let shade300: String
    let shade400: String
    let shade500: String
    let shade600: String
    let shade700: String
    let shade800: String
    let shade900: String
    let shade950: String

    init(_ shade50: String, _ shade100: String, _ shade200: String, _ shade300: String, _ shade400: String, _ shade500: String, _ shade600: String, _ shade700: String, _ shade800: String, _ shade900: String, _ shade950: String) {
        self.shade50 = shade50
        self.shade100 = shade100
        self.shade200 = shade200
        self.shade300 = shade300
        self.shade400 = shade400
        self.shade500 = shade500
        self.shade600 = shade600
        self.shade700 = shade700
        self.shade800 = shade800
        self.shade900 = shade900
        self.shade950 = shade950
    }
}

enum Tailwind {
    static let red = TailwindShades("#FEF2F2", "#FEE2E2", "#FECACA", "#FCA5A5", "#F87171", "#EF4444", "#DC2626", "#B91C1C", "#991B1B", "#7F1D1D", "#450A0A")
    static let orange = TailwindShades("#FFF7ED", "#FFEDD5", "#FED7AA", "#FDBA74", "#FB923C", "#F97316", "#EA580C", "#C2410C", "#9A3412", "#7C2D12", "#431407")
    static let amber = TailwindShades("#FFFBEB", "#FEF3C7", "#FDE68A", "#FCD34D", "#FBBF24", "#F59E0B", "#D97706", "#B45309", "#92400E", "#78350F", "#451A03")
    static let yellow = TailwindShades("#FEFCE8", "#FEF9C3", "#FEF08A", "#FDE047", "#FACC15", "#EAB308", "#CA8A04", "#A16207", "#854D0E", "#713F12", "#422006")
    static let lime = TailwindShades("#F7FEE7", "#ECFCCB", "#D9F99D", "#BEF264", "#A3E635", "#84CC16", "#65A30D", "#4D7C0F", "#3F6212", "#365314", "#1A2E05")
    static let green = TailwindShades("#F0FDF4", "#DCFCE7", "#BBF7D0", "#86EFAC", "#4ADE80", "#22C55E", "#16A34A", "#15803D", "#166534", "#14532D", "#052E16")
    static let emerald = TailwindShades("#ECFDF5", "#D1FAE5", "#A7F3D0", "#6EE7B7", "#34D399", "#10B981", "#059669", "#047857", "#065F46", "#064E3B", "#022C22")
    static let teal = TailwindShades("#F0FDFA", "#CCFBF1", "#99F6E4", "#5EEAD4", "#2DD4BF", "#14B8A6", "#0D9488", "#0F766E", "#115E59", "#134E4A", "#042F2E")
    static let cyan = TailwindShades("#ECFEFF", "#CFFAFE", "#A5F3FC", "#67E8F9", "#22D3EE", "#06B6D4", "#0891B2", "#0E7490", "#155E75", "#164E63", "#083344")
    static let sky = TailwindShades("#F0F9FF", "#E0F2FE", "#BAE6FD", "#7DD3FC", "#38BDF8", "#0EA5E9", "#0284C7", "#0369A1", "#075985", "#0C4A6E", "#082F49")
    static let blue = TailwindShades("#EFF6FF", "#DBEAFE", "#BFDBFE", "#93C5FD", "#60A5FA", "#3B82F6", "#2563EB", "#1D4ED8", "#1E40AF", "#1E3A8A", "#172554")
    static let indigo = TailwindShades("#EEF2FF", "#E0E7FF", "#C7D2FE", "#A5B4FC", "#818CF8", "#6366F1", "#4F46E5", "#4338CA", "#3730A3", "#312E81", "#1E1B4B")
    static let violet = TailwindShades("#F5F3FF", "#EDE9FE", "#DDD6FE", "#C4B5FD", "#A78BFA", "#8B5CF6", "#7C3AED", "#6D28D9", "#5B21B6", "#4C1D95", "#2E1065")
    static let purple = TailwindShades("#FAF5FF", "#F3E8FF", "#E9D5FF", "#D8B4FE", "#C084FC", "#A855F7", "#9333EA", "#7E22CE", "#6B21A8", "#581C87", "#3B0764")
    static let fuchsia = TailwindShades("#FDF4FF", "#FAE8FF", "#F5D0FE", "#F0ABFC", "#E879F9", "#D946EF", "#C026D3", "#A21CAF", "#86198F", "#701A75", "#4A044E")
    static let pink = TailwindShades("#FDF2F8", "#FCE7F3", "#FBCFE8", "#F9A8D4", "#F472B6", "#EC4899", "#DB2777", "#BE185D", "#9D174D", "#831843", "#500724")
    static let rose = TailwindShades("#FFF1F2", "#FFE4E6", "#FECDD3", "#FDA4AF", "#FB7185", "#F43F5E", "#E11D48", "#BE123C", "#9F1239", "#881337", "#4C0519")
    static let slate = TailwindShades("#F8FAFC", "#F1F5F9", "#E2E8F0", "#CBD5E1", "#94A3B8", "#64748B", "#475569", "#334155", "#1E293B", "#0F172A", "#020617")
    static let gray = TailwindShades("#F9FAFB", "#F3F4F6", "#E5E7EB", "#D1D5DB", "#9CA3AF", "#6B7280", "#4B5563", "#374151", "#1F2937", "#111827", "#030712")
    static let zinc = TailwindShades("#FAFAFA", "#F4F4F5", "#E4E4E7", "#D4D4D8", "#A1A1AA", "#71717A", "#52525B", "#3F3F46", "#27272A", "#18181B", "#09090B")
    static let neutral = TailwindShades("#FAFAFA", "#F5F5F5", "#E5E5E5", "#D4D4D4", "#A3A3A3", "#737373", "#525252", "#404040", "#262626", "#171717", "#0A0A0A")
    static let stone = TailwindShades("#FAFAF9", "#F5F5F4", "#E7E5E4", "#D6D3D1", "#A8A29E", "#78716C", "#57534E", "#44403C", "#292524", "#1C1917", "#0C0A09")
    static let taupe = TailwindShades("#FBFAF9", "#F3F1F1", "#E8E4E3", "#D8D2D0", "#ABA09C", "#7C6D67", "#5B4F4B", "#473C39", "#2B2422", "#1D1816", "#0C0A09")
    static let mauve = TailwindShades("#FAFAFA", "#F3F1F3", "#E7E4E7", "#D7D0D7", "#A89EA9", "#79697B", "#594C5B", "#463947", "#2A212C", "#1D161E", "#0C090C")
    static let mist = TailwindShades("#F9FBFB", "#F1F3F3", "#E3E7E8", "#D0D6D8", "#9CA8AB", "#67787C", "#4B585B", "#394447", "#22292B", "#161B1D", "#090B0C")
    static let olive = TailwindShades("#FBFBF9", "#F4F4F0", "#E8E8E3", "#D8D8D0", "#ABAB9C", "#7C7C67", "#5B5B4B", "#474739", "#2B2B22", "#1D1D16", "#0C0C09")
}

var isDarkMode: Bool {
    UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
}

extension TailwindShades {
    var tile: String { isDarkMode ? shade900 : shade100 }
    var glyph: String { isDarkMode ? shade300 : shade700 }
}
