/// The Flutter client. Start with [HyperView] and a [Registry]. The protocol is in docs/protocol.md.
library;

export 'src/core/element.dart' show Element;
export 'src/core/transport.dart' show HttpTransport, Request, Response, Transport, UnreachableException;
export 'src/ui/hyper_view.dart' show HyperView;
export 'src/ui/registry.dart' show Node, Registry;
