import AppKit
import SceneKit
import simd

/// Export the authored procedural models as individually transformed OBJ parts.
/// Blender's Z-up coordinates are used for the intermediate catalogue.
@main struct ExportHatMeshes {
    static func main() throws {
        let output=URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "/tmp/goose-hat-source")
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        for hat in GooseHat.allCases where hat != .none {
            guard let root=GooseHat.makeProcedural(hat) else{fatalError(hat.title)}
            var obj=["# Original Yet Another Goose accessory", "mtllib Hat-\(hat.rawValue).mtl"]
            var colors=Set<UInt32>(),offset=1,part=0
            func recurse(_ node:SCNNode) {
                if let geo=node.geometry,let src=geo.sources(for:.vertex).first {
                    let transform=node.simdWorldTransform
                    let local:[SIMD3<Float>]=src.data.withUnsafeBytes { raw in
                        (0..<src.vectorCount).map { i in
                            let base=src.dataOffset+i*src.dataStride
                            func component(_ n:Int)->Float {
                                let pos=base+n*src.bytesPerComponent
                                if src.bytesPerComponent==4{return raw.loadUnaligned(fromByteOffset:pos,as:Float.self)}
                                return Float(raw.loadUnaligned(fromByteOffset:pos,as:Double.self))
                            }
                            return SIMD3(component(0),component(1),component(2))
                        }
                    }
                    // SceneKit primitive sources use a normalized unit mesh
                    // and apply the geometry dimensions internally at render
                    // time. Bake that scale as well as the node transform.
                    guard let first=local.first else{return}
                    let lo=local.reduce(first){simd_min($0,$1)},hi=local.reduce(first){simd_max($0,$1)}
                    let bounds=geo.boundingBox
                    let bLo=SIMD3<Float>(Float(bounds.min.x),Float(bounds.min.y),Float(bounds.min.z))
                    let bHi=SIMD3<Float>(Float(bounds.max.x),Float(bounds.max.y),Float(bounds.max.z))
                    let scale=(bHi-bLo)/simd_max(hi-lo,SIMD3(repeating:0.000001))
                    let vertices=local.map { v -> SIMD3<Float> in
                        let l=(v-lo)*scale+bLo
                        let p=transform*SIMD4<Float>(l.x,l.y,l.z,1)
                        return SIMD3(p.x,-p.z,p.y)
                    }
                    obj.append("o Part_\(part)");part+=1
                    obj += vertices.map{"v \($0.x) \($0.y) \($0.z)"}
                    for (ei,element) in geo.elements.enumerated() {
                        let material=geo.materials.isEmpty ? nil:geo.materials[min(ei,geo.materials.count-1)]
                        let c=(material?.diffuse.contents as? NSColor)?.usingColorSpace(.sRGB) ?? NSColor.white.usingColorSpace(.sRGB)!
                        func b(_ v:CGFloat)->UInt32{UInt32(max(0,min(255,Int((v*255).rounded()))))}
                        let hex=b(c.redComponent)<<16 | b(c.greenComponent)<<8 | b(c.blueComponent)
                        colors.insert(hex)
                        obj.append(String(format:"usemtl c%06x",hex))
                        let indices:[Int]=element.data.withUnsafeBytes { raw in
                            (0..<element.data.count/element.bytesPerIndex).map { i in
                                let at=i*element.bytesPerIndex
                                switch element.bytesPerIndex {
                                case 1:return Int(raw.loadUnaligned(fromByteOffset:at,as:UInt8.self))
                                case 2:return Int(raw.loadUnaligned(fromByteOffset:at,as:UInt16.self))
                                default:return Int(raw.loadUnaligned(fromByteOffset:at,as:UInt32.self))
                                }
                            }
                        }
                        func face(_ ids:[Int]) {
                            guard ids.count>=3,Set(ids).count==ids.count,ids.allSatisfy({$0>=0 && $0<vertices.count}) else{return}
                            obj.append("f "+ids.map{String($0+offset)}.joined(separator:" "))
                        }
                        switch element.primitiveType {
                        case .triangles:for i in stride(from:0,to:indices.count-2,by:3){face(Array(indices[i..<i+3]))}
                        case .triangleStrip:for i in 0..<max(0,indices.count-2){face(i%2==0 ? [indices[i],indices[i+1],indices[i+2]]:[indices[i+1],indices[i],indices[i+2]])}
                        case .polygon:
                            let n=element.primitiveCount
                            var cursor=n
                            for count in indices.prefix(n) {guard count>=3,cursor+count<=indices.count else{break};face(Array(indices[cursor..<cursor+count]));cursor+=count}
                        default:break
                        }
                    }
                    offset+=vertices.count
                }
                node.childNodes.forEach(recurse)
            }
            recurse(root)
            let mtl=colors.sorted().map { hex in
                let r=Double((hex>>16)&255)/255,g=Double((hex>>8)&255)/255,b=Double(hex&255)/255
                return String(format:"newmtl c%06x\nKd %.6f %.6f %.6f\nKa 0.15 0.15 0.15\nKs 0.06 0.06 0.06\nNs 24\nillum 2\n",hex,r,g,b)
            }.joined(separator:"\n")
            try obj.joined(separator:"\n").write(to:output.appendingPathComponent("Hat-\(hat.rawValue).obj"),atomically:true,encoding:.utf8)
            try mtl.write(to:output.appendingPathComponent("Hat-\(hat.rawValue).mtl"),atomically:true,encoding:.utf8)
            print(hat.rawValue,hat.title,offset-1,part)
        }
    }
}
