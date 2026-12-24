import AppKit
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
for scale in [2,3] {
 let n = 60 * scale
 let c = CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
 c.scaleBy(x:CGFloat(scale),y:CGFloat(scale))
 let gradient = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[NSColor(red:0.02,green:0.1,blue:0.39,alpha:1).cgColor, NSColor(red:0,green:0.69,blue:0.87,alpha:1).cgColor] as CFArray,locations:nil)!
 c.drawLinearGradient(gradient,start:.zero,end:CGPoint(x:60,y:60),options:[])
 c.setStrokeColor(NSColor.white.cgColor)
 c.setLineCap(.round)
 c.setLineWidth(3.2)
 for r:CGFloat in [12,20] {
   for a:CGFloat in [0,.pi] {
     c.addArc(center:CGPoint(x:30,y:34),radius:r,startAngle:a-0.8,endAngle:a+0.8,clockwise:false)
     c.strokePath()
   }
 }
 c.setFillColor(NSColor.white.cgColor)
 c.fillEllipse(in:CGRect(x:24,y:28,width:12,height:12))
 c.move(to:CGPoint(x:30,y:29)); c.addLine(to:CGPoint(x:30,y:10)); c.strokePath()
 let png = NSBitmapImageRep(cgImage:c.makeImage()!).representation(using:.png,properties:[:])!
 try png.write(to: dir.appendingPathComponent("Radio@\(scale)x.png"))
}
let info:[String:Any] = [
 "CFBundleIdentifier":"eu.simplexsmp.funkort", "CFBundleName":"Funkort",
 "CFBundleExecutable":"Funkort","CFBundlePackageType":"APPL","CFBundleInfoDictionaryVersion":"6.0",
 "CFBundleShortVersionString":"0.3.0","CFBundleVersion":ProcessInfo.processInfo.environment["GITHUB_RUN_NUMBER"] ?? "1",
 "CFBundleDevelopmentRegion":"de","LSRequiresIPhoneOS":true,"MinimumOSVersion":"26.0",
 "UIDeviceFamily":[1],"CFBundleSupportedPlatforms":["iPhoneOS"],"UILaunchScreen": [String:String](),
 "CFBundleIcons":["CFBundlePrimaryIcon":["CFBundleIconFiles":["Radio"]]],
 "NSLocationWhenInUseUsageDescription":"Zeigt die Entfernung zu deinen Funkgeräten und merkt sich auf Wunsch den Ort eines Geräts. Dein Standort bleibt auf dem iPhone.",
 "UISupportedInterfaceOrientations":["UIInterfaceOrientationPortrait","UIInterfaceOrientationLandscapeLeft","UIInterfaceOrientationLandscapeRight"]
]
try PropertyListSerialization.data(fromPropertyList:info,format:.xml,options:0).write(to:dir.appendingPathComponent("Info.plist"))
