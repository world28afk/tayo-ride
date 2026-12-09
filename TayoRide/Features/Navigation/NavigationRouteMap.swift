import SwiftUI
import MapKit

/// 导航路线地图：画整条路线、终点和当前位置。
///
/// 以前投屏导航页只有箭头 HUD，看不到路线；这里用 MKMapView 把
/// `NavigationSession.routeCoordinates` 画出来，页面和投屏帧互相独立。
struct NavigationRouteMap: UIViewRepresentable {
    let coordinates: [CLLocationCoordinate2D]
    let destination: CLLocationCoordinate2D?
    /// 路线变化标识：变化时重建折线并缩放到整条路线。
    let revision: String

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        map.delegate = context.coordinator
        map.isPitchEnabled = false
        map.isRotateEnabled = false
        map.showsCompass = false
        map.showsScale = false
        map.showsTraffic = false
        map.showsUserLocation = true
        map.pointOfInterestFilter = .excludingAll
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        guard coordinator.revision != revision else { return }
        coordinator.revision = revision

        map.removeOverlays(map.overlays)
        map.removeAnnotations(map.annotations.filter { !($0 is MKUserLocation) })

        if coordinates.count >= 2 {
            let line = MKPolyline(coordinates: coordinates, count: coordinates.count)
            map.addOverlay(line)
            map.setVisibleMapRect(
                line.boundingMapRect,
                edgePadding: UIEdgeInsets(top: 36, left: 36, bottom: 36, right: 36),
                animated: false
            )
        }

        if let destination {
            let pin = MKPointAnnotation()
            pin.coordinate = destination
            pin.title = "终点"
            map.addAnnotation(pin)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var revision = ""

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let polyline = overlay as? MKPolyline else {
                return MKOverlayRenderer(overlay: overlay)
            }
            let renderer = MKPolylineRenderer(polyline: polyline)
            renderer.strokeColor = UIColor(Theme.Palette.accent)
            renderer.lineWidth = 5
            renderer.lineCap = .round
            renderer.lineJoin = .round
            return renderer
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard !(annotation is MKUserLocation) else { return nil }
            let identifier = "destination"
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? MKMarkerAnnotationView
                ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: identifier)
            view.annotation = annotation
            view.markerTintColor = UIColor(Theme.Palette.accent)
            view.glyphImage = UIImage(systemName: "flag.checkered")
            view.canShowCallout = false
            return view
        }
    }
}
