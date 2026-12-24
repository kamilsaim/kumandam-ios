import Foundation

/// Android TV kumanda protokolüne yetecek kadar protobuf. Akışta her mesajın önünde varint uzunluk var.
struct Mesaj {
    enum Deger { case sayi(Int), metin(String), bayt(Bayt), ic(Mesaj) }
    let alanlar: [(Int, Deger)]
    init(_ a: (Int, Deger)...) { alanlar = a }

    var bayt: Bayt {
        var o = Bayt()
        func ekle(_ no: Int, _ b: Bayt) { o += varint(no << 3 | 2) + varint(b.count) + b }
        for (no, d) in alanlar {
            switch d {
            case .sayi(let n): o += varint(no << 3) + varint(n)
            case .metin(let s): ekle(no, s.bayt)
            case .bayt(let b): ekle(no, b)
            case .ic(let m): ekle(no, m.bayt)
            }
        }
        return o
    }
    var cerceve: Bayt { let b = bayt; return varint(b.count) + b }
}

func varint(_ n: Int) -> Bayt {
    var o = Bayt(), x = UInt64(bitPattern: Int64(n))
    repeat { let b = UInt8(x & 0x7f); x >>= 7; o.append(x != 0 ? b | 0x80 : b) } while x != 0
    return o
}

private let bozukVeri = KumandaHatasi("TV'den bozuk veri geldi")

struct Cozulmus {
    private var sayilar: [Int: UInt64] = [:]
    private var baytlar: [Int: Bayt] = [:]

    init(_ b: Bayt) throws {
        var i = 0
        func oku() throws -> UInt64 {
            var x: UInt64 = 0, k: UInt64 = 0
            while true {
                guard i < b.count, k <= 63 else { throw bozukVeri }
                let v = b[i]; i += 1
                x |= UInt64(v & 0x7f) << k
                if v & 0x80 == 0 { return x }
                k += 7
            }
        }
        func parca(_ n: UInt64) throws -> Bayt {
            guard n <= UInt64(b.count - i) else { throw bozukVeri }
            defer { i += Int(n) }
            return Array(b[i..<(i + Int(n))])
        }
        while i < b.count {
            let k = try oku()
            guard k >> 3 < 1 << 29 else { throw bozukVeri }
            let no = Int(k >> 3)
            switch k & 7 {
            case 0: let v = try oku(); if sayilar[no] == nil { sayilar[no] = v }
            case 1: _ = try parca(8)
            case 2: let v = try parca(oku()); if baytlar[no] == nil { baytlar[no] = v }
            case 5: _ = try parca(4)
            default: throw bozukVeri
            }
        }
    }

    func var_(_ no: Int) -> Bool { sayilar[no] != nil || baytlar[no] != nil }
    func sayi(_ no: Int) -> Int? { sayilar[no].map { Int(Int32(truncatingIfNeeded: $0)) } }
    func bayt(_ no: Int) -> Bayt? { baytlar[no] }
    func metin(_ no: Int) -> String { String(decoding: baytlar[no] ?? [], as: UTF8.self) }
    func ic(_ no: Int) throws -> Cozulmus? { try baytlar[no].map { try Cozulmus($0) } }
}

/// Parça parça gelen akıştan tam mesajları ayıklar.
struct CerceveOkuyucu {
    private var tampon = Bayt()

    mutating func ekle(_ b: Bayt) throws -> [Bayt] {
        tampon += b
        var s: [Bayt] = [], i = 0
        while true {
            var n = 0, k = 0, j = i, tam = false
            while j < tampon.count, k <= 28 {
                let v = Int(tampon[j]); j += 1
                n |= (v & 0x7f) << k; k += 7
                if v & 0x80 == 0 { tam = true; break }
            }
            if (!tam && k > 28) || n > 1_000_000 { throw bozukVeri }
            if !tam || j + n > tampon.count { break }
            s.append(Array(tampon[j..<(j + n)]))
            i = j + n
        }
        tampon.removeFirst(i)
        return s
    }
}
