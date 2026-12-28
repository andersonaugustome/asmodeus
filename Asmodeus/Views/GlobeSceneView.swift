import SceneKit
import SharedModels
import SwiftUI

struct GlobeSceneView: NSViewRepresentable {
    var events: [AccessEvent]
    var server: ServerLocation?
    var autoRotate: Bool
    var onSelect: (AccessEvent) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelect: onSelect)
    }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = context.coordinator.scene
        view.backgroundColor = .clear
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.antialiasingMode = .multisampling4X
        let click = NSClickGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleClick(_:)))
        view.addGestureRecognizer(click)
        context.coordinator.view = view
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        context.coordinator.onSelect = onSelect
        context.coordinator.render(events: events, server: server, autoRotate: autoRotate)
    }

    final class Coordinator: NSObject {
        let scene = SCNScene()
        let globe = SCNNode()
        let overlay = SCNNode()
        weak var view: SCNView?
        var onSelect: (AccessEvent) -> Void
        private var eventByNode: [SCNNode: AccessEvent] = [:]

        init(onSelect: @escaping (AccessEvent) -> Void) {
            self.onSelect = onSelect
            super.init()
            let sphere = SCNSphere(radius: 1)
            sphere.segmentCount = 72
            let material = SCNMaterial()
            material.diffuse.contents = NSColor(calibratedRed: 0.02, green: 0.07, blue: 0.12, alpha: 1)
            material.emission.contents = NSColor(calibratedRed: 0.01, green: 0.08, blue: 0.12, alpha: 1)
            material.specular.contents = NSColor(calibratedWhite: 0.18, alpha: 1)
            material.shininess = 0.08
            sphere.materials = [material]
            globe.geometry = sphere
            scene.rootNode.addChildNode(globe)
            scene.rootNode.addChildNode(overlay)
            addGrid()

            let camera = SCNNode()
            camera.camera = SCNCamera()
            camera.camera?.fieldOfView = 42
            camera.position = SCNVector3(0, 0.15, 3.2)
            scene.rootNode.addChildNode(camera)

            let light = SCNNode()
            light.light = SCNLight()
            light.light?.type = .omni
            light.light?.intensity = 280
            light.position = SCNVector3(2.4, 1.6, 3.2)

            let ambient = SCNNode()
            ambient.light = SCNLight()
            ambient.light?.type = .ambient
            ambient.light?.intensity = 180
            ambient.light?.color = NSColor(calibratedRed: 0.25, green: 0.55, blue: 0.7, alpha: 1)
            scene.rootNode.addChildNode(ambient)
            scene.rootNode.addChildNode(light)
        }

        func render(events: [AccessEvent], server: ServerLocation?, autoRotate: Bool) {
            overlay.childNodes.forEach { $0.removeFromParentNode() }
            eventByNode.removeAll()
            if autoRotate {
                if globe.action(forKey: "spin") == nil {
                    globe.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 48)), forKey: "spin")
                    overlay.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 48)), forKey: "spin")
                }
            } else {
                globe.removeAction(forKey: "spin")
                overlay.removeAction(forKey: "spin")
            }

            if let server {
                let node = marker(color: NSColor.systemTeal, radius: 0.025)
                node.position = Self.position(latitude: server.latitude, longitude: server.longitude, radius: 1.02)
                overlay.addChildNode(node)
            }

            for event in events.prefix(80) {
                guard let geo = event.geo, !(geo.latitude == 0 && geo.longitude == 0) else { continue }
                let color: NSColor
                switch event.kind {
                case .access: color = NSColor(calibratedRed: 0.35, green: 0.92, blue: 0.95, alpha: 1)
                case .suspicious: color = NSColor(calibratedRed: 0.98, green: 0.74, blue: 0.28, alpha: 1)
                case .attack, .blocked: color = NSColor(calibratedRed: 0.98, green: 0.28, blue: 0.48, alpha: 1)
                }
                let node = marker(color: color, radius: event.kind == .access ? 0.012 : 0.02)
                node.position = Self.position(latitude: geo.latitude, longitude: geo.longitude, radius: 1.03)
                node.name = event.id
                overlay.addChildNode(node)
                eventByNode[node] = event
                if let server {
                    overlay.addChildNode(arc(
                        fromLat: geo.latitude,
                        fromLon: geo.longitude,
                        toLat: server.latitude,
                        toLon: server.longitude,
                        color: color
                    ))
                }
            }
        }

        @MainActor @objc func handleClick(_ gesture: NSClickGestureRecognizer) {
            guard let view else { return }
            let point = gesture.location(in: view)
            let hits = view.hitTest(point, options: [.searchMode: SCNHitTestSearchMode.all.rawValue])
            for hit in hits {
                if let event = eventByNode[hit.node] {
                    onSelect(event)
                    return
                }
            }
        }

        private func addGrid() {
            for latitude in stride(from: -60, through: 60, by: 30) {
                globe.addChildNode(ring(latitude: Double(latitude)))
            }
        }

        private func ring(latitude: Double) -> SCNNode {
            let points = (0...64).map { index -> SCNVector3 in
                let longitude = Double(index) / 64 * 360 - 180
                return Self.position(latitude: latitude, longitude: longitude, radius: 1.005)
            }
            return lineNode(points: points, color: NSColor(calibratedWhite: 1, alpha: 0.12))
        }

        private func marker(color: NSColor, radius: CGFloat) -> SCNNode {
            let sphere = SCNSphere(radius: radius)
            let material = SCNMaterial()
            material.diffuse.contents = color
            material.emission.contents = color
            sphere.materials = [material]
            return SCNNode(geometry: sphere)
        }

        private func arc(fromLat: Double, fromLon: Double, toLat: Double, toLon: Double, color: NSColor) -> SCNNode {
            let steps = 28
            let points = (0...steps).map { index -> SCNVector3 in
                let t = Double(index) / Double(steps)
                let lat = fromLat + (toLat - fromLat) * t
                let lon = fromLon + (toLon - fromLon) * t
                let lift = 1.02 + sin(t * .pi) * 0.28
                return Self.position(latitude: lat, longitude: lon, radius: lift)
            }
            return lineNode(points: points, color: color.withAlphaComponent(0.85))
        }

        private func lineNode(points: [SCNVector3], color: NSColor) -> SCNNode {
            let source = SCNGeometrySource(vertices: points)
            var indices: [Int32] = []
            for index in 0..<(points.count - 1) {
                indices.append(Int32(index))
                indices.append(Int32(index + 1))
            }
            let element = SCNGeometryElement(indices: indices, primitiveType: .line)
            let geometry = SCNGeometry(sources: [source], elements: [element])
            let material = SCNMaterial()
            material.diffuse.contents = color
            material.emission.contents = color
            geometry.materials = [material]
            return SCNNode(geometry: geometry)
        }

        static func position(latitude: Double, longitude: Double, radius: Double) -> SCNVector3 {
            let lat = latitude * .pi / 180
            let lon = longitude * .pi / 180
            let x = radius * cos(lat) * sin(lon)
            let y = radius * sin(lat)
            let z = radius * cos(lat) * cos(lon)
            return SCNVector3(x, y, z)
        }
    }
}
