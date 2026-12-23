// Which sessions of the script editor are alive. In a browser the tabs share
// their storage, elsewhere there is only this one app.
export 'session_claim_io.dart'
    if (dart.library.js_interop) 'session_claim_web.dart';
