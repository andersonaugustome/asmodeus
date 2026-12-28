import AppKit
import SceneKit
import SharedModels
import SwiftUI

struct GlobeSceneView: NSViewRepresentable {
    @Environment(\.colorScheme) private var colorScheme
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
        view.backgroundColor = Self.sceneBackground(for: colorScheme)
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        let click = NSClickGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleClick(_:)))
        view.addGestureRecognizer(click)
        context.coordinator.view = view
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        let background = Self.sceneBackground(for: colorScheme)
        view.backgroundColor = background
        context.coordinator.scene.background.contents = background
        context.coordinator.onSelect = onSelect
        context.coordinator.render(events: events, server: server, autoRotate: autoRotate)
    }

    private static func sceneBackground(for colorScheme: ColorScheme) -> NSColor {
        colorScheme == .dark ? NSColor(calibratedWhite: 0.16, alpha: 1) : .white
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
            sphere.segmentCount = 96
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.diffuse.contents = Self.worldMap() ?? NSColor(calibratedWhite: 0.96, alpha: 1)
            material.diffuse.magnificationFilter = .linear
            material.diffuse.minificationFilter = .linear
            material.diffuse.mipFilter = .linear
            material.diffuse.wrapS = .repeat
            material.diffuse.wrapT = .clamp
            material.locksAmbientWithDiffuse = true
            material.transparency = 1
            material.blendMode = .replace
            material.writesToDepthBuffer = true
            material.readsFromDepthBuffer = true
            sphere.materials = [material]
            globe.geometry = sphere
            scene.background.contents = NSColor.white
            addRim()
            scene.rootNode.addChildNode(globe)
            scene.rootNode.addChildNode(overlay)
            addGrid()

            let camera = SCNNode()
            camera.camera = SCNCamera()
            camera.camera?.fieldOfView = 38
            camera.position = SCNVector3(0, 0.08, 3.35)
            scene.rootNode.addChildNode(camera)
        }

        func render(events: [AccessEvent], server: ServerLocation?, autoRotate: Bool) {
            overlay.childNodes.forEach { $0.removeFromParentNode() }
            eventByNode.removeAll()
            if autoRotate {
                if globe.action(forKey: "spin") == nil {
                    globe.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 64)), forKey: "spin")
                    overlay.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 64)), forKey: "spin")
                }
            } else {
                globe.removeAction(forKey: "spin")
                overlay.removeAction(forKey: "spin")
            }

            if let server {
                let node = marker(color: NSColor(calibratedWhite: 0.05, alpha: 1), radius: 0.022)
                node.position = Self.position(latitude: server.latitude, longitude: server.longitude, radius: 1.02)
                overlay.addChildNode(node)
            }

            for event in events.prefix(80) {
                guard let geo = event.geo, !(geo.latitude == 0 && geo.longitude == 0) else { continue }
                let color: NSColor
                switch event.kind {
                case .access: color = NSColor(calibratedWhite: 0.12, alpha: 1)
                case .suspicious: color = NSColor(calibratedRed: 0.55, green: 0.38, blue: 0.08, alpha: 1)
                case .attack, .blocked: color = NSColor(calibratedRed: 0.72, green: 0.12, blue: 0.16, alpha: 1)
                }
                let node = marker(color: color, radius: event.kind == .access ? 0.012 : 0.018)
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

        private func addRim() {
            let rim = SCNSphere(radius: 1.012)
            rim.segmentCount = 96
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.diffuse.contents = NSColor(calibratedWhite: 0.12, alpha: 0.18)
            material.transparency = 0.18
            material.isDoubleSided = false
            material.cullMode = .front
            material.writesToDepthBuffer = false
            rim.materials = [material]
            globe.addChildNode(SCNNode(geometry: rim))
        }

        private func addGrid() {
            for latitude in stride(from: -60, through: 60, by: 30) {
                globe.addChildNode(ring(latitude: Double(latitude), meridian: false))
            }
            for longitude in stride(from: -180, to: 180, by: 30) {
                globe.addChildNode(ring(latitude: Double(longitude), meridian: true))
            }
        }

        private func ring(latitude: Double, meridian: Bool) -> SCNNode {
            let points = (0...96).map { index -> SCNVector3 in
                let step = Double(index) / 96
                if meridian {
                    let lat = step * 180 - 90
                    return Self.position(latitude: lat, longitude: latitude, radius: 1.004)
                }
                let longitude = step * 360 - 180
                return Self.position(latitude: latitude, longitude: longitude, radius: 1.004)
            }
            return lineNode(points: points, color: NSColor(calibratedWhite: 0.25, alpha: 0.16))
        }

        private func marker(color: NSColor, radius: CGFloat) -> SCNNode {
            let sphere = SCNSphere(radius: radius)
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.diffuse.contents = color
            sphere.materials = [material]
            return SCNNode(geometry: sphere)
        }

        private func arc(fromLat: Double, fromLon: Double, toLat: Double, toLon: Double, color: NSColor) -> SCNNode {
            let steps = 32
            let points = (0...steps).map { index -> SCNVector3 in
                let t = Double(index) / Double(steps)
                let lat = fromLat + (toLat - fromLat) * t
                let lon = fromLon + (toLon - fromLon) * t
                let lift = 1.02 + sin(t * .pi) * 0.22
                return Self.position(latitude: lat, longitude: lon, radius: lift)
            }
            return lineNode(points: points, color: color.withAlphaComponent(0.8))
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
            material.lightingModel = .constant
            material.diffuse.contents = color
            geometry.materials = [material]
            return SCNNode(geometry: geometry)
        }

        private static func worldMap() -> NSImage? {
            let url = Bundle.main.url(forResource: "world-map", withExtension: "png")
                ?? Bundle.main.url(forResource: "world-map", withExtension: "png", subdirectory: "Resources")
            guard let url else { return nil }
            return NSImage(contentsOf: url)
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
