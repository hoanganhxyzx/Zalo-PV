from pathlib import Path
import plistlib, json, re

host = plistlib.loads(Path('Info.plist').read_bytes())

for share in (True,False):
    name = 'PVShare' if share else 'PVBlocker'
    base = Path('build/PlugIns')/(name+'.appex')
    base.mkdir(parents=True, exist_ok=True)
    extension = dict(NSExtensionPointIdentifier='com.apple.ui-services' if share else 'com.apple.Safari.content-blocker',
                     NSExtensionPrincipalClass='PVShareController' if share else 'PVBlocker')
    if share:
        rules = {'NSExtensionActivationSupportsText':True}
        for t in ('File','Image','Movie','WebURL'):
            rules['NSExtensionActivationSupports'+t+'WithMaxCount']=1
        extension['NSExtensionAttributes']=dict(NSExtensionActivationRule=rules)
    else:
        rules = []
        for domain in ('doubleclick.net','googlesyndication.com','googleadservices.com'):
            pattern = r'^https?://([a-z0-9-]+\.)*'+re.escape(domain)+'/'
            for sample in [domain, 'a.b.'+domain]:
                assert re.match(pattern, 'https://'+sample+'/ad')
            for sample in ['chat.zalo.me','zalo.me','not'+domain,domain+'.example.org']:
                assert not re.match(pattern, 'https://'+sample+'/')
            rules.append({'trigger':{'url-filter':pattern,'if-domain':['chat.zalo.me']},'action':{'type':'block'}})
        (base/'rules.json').write_text(json.dumps(rules))
    info = dict(CFBundleIdentifier=host['CFBundleIdentifier']+'.'+name.lower(),CFBundleExecutable=name,
                CFBundleDisplayName='PV Sổ khách' if share else 'PV • Zalo Web',
                CFBundleName=name,CFBundlePackageType='XPC!',CFBundleInfoDictionaryVersion='6.0',
                CFBundleShortVersionString=host['CFBundleShortVersionString'],CFBundleVersion=host['CFBundleVersion'],
                CFBundleDevelopmentRegion='vi',CFBundleSupportedPlatforms=['iPhoneOS'],UIDeviceFamily=[1],
                MinimumOSVersion='16.0',NSExtension=extension,
                NSFaceIDUsageDescription='Xác minh trước khi mở sổ khách trên máy.')
    (base/'Info.plist').write_bytes(plistlib.dumps(info))
