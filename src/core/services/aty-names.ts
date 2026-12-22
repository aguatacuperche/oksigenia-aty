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

import type { CoreSite } from '@classes/sites/site';

/**
 * Aty: the site's plugin is local_tekoaty since 21 December 2026; before, local_oksigeniaaty. The app speaks to it by the
 * new name and still understands the old one: a site that has not changed yet, and the links and QR codes already given.
 */
export class AtyNames {

    /** The plugin's name. */
    static readonly PLUGIN = 'local_tekoaty';

    /** The name it had until 21 December 2026. */
    static readonly OLD_PLUGIN = 'local_oksigeniaaty';

    /** The plugin's folder, by either name, for a regular expression. */
    static readonly FOLDER = '(?:teko|oksigenia)aty';

    /** The field of login/token.php's request that says the app knows the plugin's pages by the new name. */
    static readonly KNOWS_TEKO = { atylaunch: 'teko' };

    /**
     * The name of one of the plugin's web service functions on a site: the new one when the site has it, else the old.
     *
     * @param site The site.
     * @param name The function without the plugin's name (e.g. renew).
     * @returns The function's full name.
     */
    static wsFunction(site: CoreSite, name: string): string {
        const teko = `${AtyNames.PLUGIN}_${name}`;

        return site.wsAvailable(teko) ? teko : `${AtyNames.OLD_PLUGIN}_${name}`;
    }

    /**
     * Whether the site has one of the plugin's web service functions, by either name.
     *
     * @param site The site.
     * @param name The function without the plugin's name.
     * @returns Whether it has it.
     */
    static wsAvailable(site: CoreSite, name: string): boolean {
        return site.wsAvailable(`${AtyNames.PLUGIN}_${name}`) || site.wsAvailable(`${AtyNames.OLD_PLUGIN}_${name}`);
    }

    /**
     * The plugin's component on a site, for its content in the app: the new name when the site has it, else the old.
     *
     * @param site The site.
     * @returns The component.
     */
    static component(site: CoreSite | undefined): string {
        return !site || site.wsAvailable(`${AtyNames.PLUGIN}_renew`) ? AtyNames.PLUGIN : AtyNames.OLD_PLUGIN;
    }

    /**
     * The address of one of the plugin's pages on a site, by the new name.
     *
     * @param siteUrl The site's address.
     * @param page The page (e.g. token.php).
     * @returns The address.
     */
    static page(siteUrl: string, page: string): string {
        return `${siteUrl}/local/tekoaty/${page}`;
    }

    /**
     * The address of one of the plugin's pages by the old name, for a site that has not changed yet.
     *
     * @param siteUrl The site's address.
     * @param page The page.
     * @returns The address.
     */
    static oldPage(siteUrl: string, page: string): string {
        return `${siteUrl}/local/oksigeniaaty/${page}`;
    }

}
