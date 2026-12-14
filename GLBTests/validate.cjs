// npm install --ignore-scripts --prefix <temp> gltf-validator@2.0.0-dev.3.10
const v = require(process.argv[2]), path = require('node:path'), fs = require('node:fs');
(async () => {
    for (const file of fs.readdirSync(process.argv[3]).filter(p => p.endsWith('.glb'))) {
        const result = await v.validateBytes(new Uint8Array(fs.readFileSync(path.join(process.argv[3], file))), { uri: file });
        const i = result.issues;
        console.log(file, i.numErrors, "errors,", i.numWarnings, "warnings,", i.numInfos, "notes");
        if (i.numErrors || i.numWarnings) {
            console.error(i.messages.slice(0, 5));
            process.exitCode = 1;
        }
    }
})().catch(error => { console.error(error); process.exitCode = 1; });
