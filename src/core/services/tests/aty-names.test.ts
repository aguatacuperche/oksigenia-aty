// (C) Copyright 2015 Moodle Pty Ltd.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

import { CoreSite } from '@classes/sites/site';
import { AtyLogin } from '@services/aty-login';
import { AtyNames } from '@services/aty-names';

/**
 * Aty: the site's plugin by its new name (local_tekoaty) and by the old one (local_oksigeniaaty).
 */
describe('AtyNames', () => {

    const siteWith = (functions: string[]): CoreSite =>
        ({ wsAvailable: (name: string) => functions.includes(name) }) as unknown as CoreSite;

    it('calls the plugin by its new name where the site has it, and by the old one where it does not', () => {
        const teko = siteWith(['local_tekoaty_renew', 'local_oksigeniaaty_renew']);
        const old = siteWith(['local_oksigeniaaty_renew']);

        expect(AtyNames.wsFunction(teko, 'renew')).toBe('local_tekoaty_renew');
        expect(AtyNames.wsFunction(old, 'renew')).toBe('local_oksigeniaaty_renew');
        expect(AtyNames.wsAvailable(old, 'renew')).toBe(true);
        expect(AtyNames.wsAvailable(siteWith([]), 'renew')).toBe(false);
        expect(AtyNames.component(teko)).toBe('local_tekoaty');
        expect(AtyNames.component(old)).toBe('local_oksigeniaaty');
    });

    it('takes a sign-in link by either name, and nothing that only looks like one', () => {
        const key = 'abc123';
        const teko = AtyLogin.getSchemeFromMagicLink(`https://aula.example.com/local/tekoaty/open.php?key=${key}`);
        const old = AtyLogin.getSchemeFromMagicLink(`https://aula.example.com/local/oksigeniaaty/open.php?key=${key}`);

        expect(teko).toBeDefined();
        expect(old).toBe(teko);
        expect(AtyLogin.getSchemeFromMagicLink(`https://aula.example.com/local/otheraty/open.php?key=${key}`)).toBeUndefined();
    });

});
