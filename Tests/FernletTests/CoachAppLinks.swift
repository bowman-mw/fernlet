import CryptoKit
import Foundation

/// Links as the Coach app makes them: its own `PlanLink`, `RecipeLink` and `KeyLink` wrote each of these, on 28 December 2026. **Never changed.**
nonisolated enum CoachAppLinks {
    /// The coach's id in all of them.
    static let coach = UUID(uuidString: "C0AC0000-0000-4000-8000-000000000051") ?? UUID()
    /// What the coach calls the trainee the plan and the recipe are for.
    static let alex = UUID(uuidString: "0A1E0000-0000-4000-8000-00000000A1E0") ?? UUID()
    /// When they were made.
    static let made = Date(timeIntervalSince1970: 1_797_008_400)
    /// The six digits the Coach app showed for the key in ``keyLink``.
    static let keyNumber = "613146"

    /// The key that signed them.
    static func key() throws -> Curve25519.Signing.PrivateKey { try .init(rawRepresentation: Data(repeating: 2, count: 32)) }

    /// A week for Alex, signed.
    static let plan = """
        https://fernlet.com/plan/#v1.QwFQB8CEdb1O7ZXfb9owEMf_lcjPCYohkIS3hABF1bqu7Ya0qZpM4jQuiR1sZ0AR___vOoS10v7Sqr82D5bPvvnf3sZ\
        TboVSQtEDDHWIZGqKRG41c-Jx28cwSPJmHr4-R_jTipKHijvY1yISuiwcip5CXVnVawUzK-BMdW1AtCD3s-dtwoDB1vFAycIBx1ndiL_u1E_jqLA64FvRTIQ\
        xX7ou24AqW1Ul4Sb0lrJhCmwtxePqW2Uka1Cw287s5nxjG4g_GDKqK6p0QrZomJNSURspqhQT_OBLN1SmDI5a665hGeGpEexayqpJo6hFtKULai2E_1qI6Nj\
        sVC2jPUqsG2rWRpDVooMDBbmspfU1TwTM4DF2TVMOut7d3T_FJUy0WtCwt_KdbH-N-jByfRtzZaMm4YKi0pv9OFqUdoUz4aE7W1ciYVFEVNSZrp0mSaNJBlI\
        bIt_MgJ_OLVPmXVfMNOyeYnsRME4_RLcewf-auDeW4D334G_GvjgLcD9d-D_AxxOacb0_I8-_DIX2fw7Z6Hp8wuz2mH9OZGU1dQurYLU61NJBh1EwS8DFH48\
        H2Ov1HH8S9B0v_xIkTjrzESfw4Sryxn2Acg79KC1qRL1Sad2oHg9JE6ktRsnRrZsojBMGjNKW1efXn_tuaMayqtZz5wVUshcri6DxQv_OD-7NOg-Did8bNVF\
        K3jWTifrPqfl-5qc9Msw828_mpyz72oaPZxnH5aLZrXBvrq-XyuZX8wupzrDcfp141xc4Zs8Xsfm7bQAdTfC439N_X3MNvj-eu9r_BA
        """

    /// The same week for nobody in particular, not signed.
    static let unaddressed = """
        https://fernlet.com/plan/#v1.QwFQBzO1Njt17ZVNb9swDIb_iqGzFdiJP3OLY2foZRg2YD0MPcg2Uwu1JU-S1xpB__vsoJ03SbgVa9BodBJEmX1KPAH\
        NHKsmqhix3hNdkSdbeau3hotMW2C15Ng8r9IlL_BOsAo8neJVupOmbQ2IISLZjZJDhruXjAwEk0zn0vibKQRl7q0yAu5jSLw4KmWexv_wmSdhPMAYztWo6gf\
        p7HnJVjaJX3LhG1tksy5Rnv8eiztkpqNmix_7ezhRtTwhMlY_UX8HbXI2kuWWtRpcokFrLsUhFp5AVRxdk3U_8JqJygrOHe30bNDgMOOYBpxSGiO7_82W_yB\
        Kv5-jfA17XJQp61CAJ9b3J0uYHVFLU6Ew9W9TgabF3d8_5-dCVJbSto-Tj_Of_f7Ogi-84lD1xYhtooEPemsf1IY9snBdOjs-VKY1NgWzLctLbSZsAqpaxHY\
        gX-_43Uvmc1fMDNqeInsQsEGvUpeXIF_GHjwGeDhFfiHgUefAR5fgb8HOHqh5ubI842h_MP3PsRo8FhfM7s71b5nqnKGfYDW814deZuQwCm5yDImLIvKDxYL\
        GmySkQernNF0H_Oc3jbJUHBc4aP8N4XTXQsZ-g7DtNg0Ebpsw32fJqtDPlCEGKVVVBb1_9dK1bLgwo_58QHP_05Ce3_Ag
        """

    /// A recipe for Alex, signed.
    static let recipe = """
        https://fernlet.com/recipe/#v1.QwFSB_22mX5FjZVtb6M4EMe_isXrgLAxT3nH4_V22-tdu9pbdbWqHHAaWsCsMW3T_Vb77DZAHsmmq4wXCsuf3nxnP\
        DL-0TLBspc1_aUWuzbXIDCITHn140f7l7ZbjY2Nt_ptWs4nBa28y0pZAVU7BYclmXXBkD0CiL-gkODlALO07ip4lOcApQO3J0Pw4dncSx_6TvUTJw0grMVyw\
        GKXd81TQ-kZ1ojhVgCII3u0-Bm5TyVF3evsrov1xef1y9f7yv7_LzdevXy5vnu8kW36-uXKf7i6fOt--u5t9vT4-u3fu3xdr9OXu9zENv7k6U389ok4_Dvn8\
        Fv8DkpJnRcP76DNRNaLmtWq1-XdIRv0geV7AOhJdDeE5-6BvRdeAaat4s92z_NrN3LKy9xQWXCySK8tiKbH68k72tR7MJb_QoY3IBX5hAXpa9Cd3zb3iOSjh\
        YlO0M_5XKtDZlTvKjhlD3TfnYMNtUarGdaVxe9XgZB9G5vscTfUvGeGsmuXQFZCfBQ8HZK_dc9AWT2FYrKFmgcok8A4YuEpi-xZFQTfVUc48wR3XReiPgvDH\
        8CsE9YfTJZFNsDg_Dlp-xTIp2qE2Tkz2eqbhbM7JW4e8lOIZEjiRpyfyX_kDV2xRctQqkT2dDYpOr_CI_uUsPPlTGdVk8823pHXx-P0dq0R6VBD5x8W8m25K\
        vZyhbiabh-Qe52hsb-ChbdHPO_EdMg9rnqPHXlkleiRo9dkfH_48WRD_isD78n48dEr28v1I69X4Nx288lyfkbRytW_Lg30p0JPnDctgp5GagVbCHxUq9bo-\
        57LZ-jo8eb7ITA2dd5JpqCEb3km6rzf9czt_0AxIHLjYcnXiU0unYUJhaEau7nkpTYLEinBiA1jxV7UdSnN0K5aK1yAOd953BtzU_2G-I1Tl6GArcGBI7SHj\
        Y8yOYtjrxfKJT17F0L4oCPTT9JEiD2PYj-rtEkOcDfz9v_duNhkBhK10ChhFhhBzG0gOIbJU9ihVG2CzZ0PeJGjquHkZvqNMEQrA-_HZu6lh9Y_oe2n4UmwR\
        VVxibrhYiYuoSUrS8QaJtUkVkIxCYgJ-UtjCgoh0QMnwrpthjQKCKEk_IQeF3cQGFVXIMaFFOUPN2AFDrOVQgkpA2664nEiZFFvEo77up36o0zjBupckoR4G\
        _lhUGcRLYpv2e1CXLoft7rb7Mxnw2QtQ7eTTINcZQl89ctv3sm_fVrEQvG-Dko193_v60dGf4H
        """

    /// The coach's fourth key for check-ins, signed.
    static let keyLink = """
        https://fernlet.com/coach-key/#v1.RksAAcCsAAAAAEAAgAAAAAAAAFEAAAAE7XRat8CiZvy8JHZTfzZLOUo6vdFLV-VP_x3QAwmygPiOlxcbLbLx-D\
        Ces73JOecImxOQBl9UhxDJK4xkL91ArPVEtQmSVLUqX_7FdcujmYKiw6YGq3tFwrv7i4s8y6NNgTYZO82Dl4MDoRnxBY32JdHceXcOJAbjIX_oTxy-4jHWEg\
        SHLGww3ptlaPP5Rxz2wcDJVUh4xp1CcUbMEks6pglSBKs2pw5QKEL_ycN0hsWebIm2xcGBd4S39xoArwRNIKhuYUVFN3Rmj0sjwJIQsjAuCzlOqBSgVZVQ_n\
        -RbsKNB9lsjZnKdHSEMDpwC1GhUtmiG2lwFakJI-Lw6xwJ2B8CUQ0Ooa2hbelqk_MRIi_7oYe1KAy2oVVSI00GpU9QylobaEkNJVMyJpffy3O3uPeTYbUGyR\
        cgtHTzo0_KBZky3W1rIML6voSGwl_BhknmdWD-ro8I6I0isqYPUWxlbCqmwZ9CilE_RlAqCgz_CGKcQVSwIvK-VVZ-YiK2wkJRTTIX_tQKyYBAJNssKAnNMN\
        AzXyRHMTc7WAKFXKWM_1sAFLUVX7oM6NNdtogbLSzQhBCV8rPNFa7tf-Sq9JqSSMjYpWmyp55yyA-uIHWsx_0MaEhnOKJ7C5-mQ0_itL2-gxzfhP-hud8Msg\
        6hJ7AKUIRFxAwpgTt1UNwXh2cOMa_z6WQ_KUjbSiJZUca1FaTatyjTTTJFhJgVHd0zdHL2MononVgNytgrXiyUUG_C2wo_kcIZLPNAyZxasZwSn5O-5JZ1eF\
        RPKpViVeYNIxi0s1nCIqQGcPxebsgmfoiClqFC_KuseTfNAukSNx4A5LLACm1yXAWdlaLnCeho_D4d52YuMBUBDbYEJFjtyOARqbOE__WJJ6AhlHumxQTZKf\
        fxWA56cOGNBW7zc49RvOvdoD8sW0iGO2QygwsrIkABNeP7aY_ZjCZGOqxtwy6kgx6PqIf9momF6xj_DKjfhY7FSSy5Tquy8GwiXBsjzMOreNYq-x7_zjwboV\
        Chi0kt7juB0znKvZQuaqyqqMO5MNKzJHDOUOkifnp-k2IFxgM0t9pBjEJm_WyIrTteQdnye1oO6lObOIbRJKgnIoJFaupMoxUFK90Wsq2FBBctWuvp9OsgO2\
        eg9_-jau5pJYM2jNrMkcnLl51wiUo6MC6OFcqFetoazGlSqSH_wpbayDs-krfAF1_RoS_CymNstxrHdVFyVoyDoy0YFgnLeU2WCV6ybCAXDOf7TIFHPnOVBH\
        MX-yHT1DKJvpP_4PmZ76e0cXRpS-glEPqVl7Jz6YpWsPjM-jhJCGWXfwrK_XdmfiMLQIohvxOb3aVa_h2eLSHNoZayRflwOYgFwnEFDrMLJS8MS0nW0S6w4M\
        hWEbUojOkUjMWe-thhzNsGP_yWVntzwzOCCqNGtA0IS3gzV_jOOL8qUhSeWht1JEhUpBG9JVgTe1t-Yf0gKAKEaV_1KieuKYXqDSFuRbEcfqz31NFALJZsjr\
        NJAxvDxx5p2J0CTWwcTRoeYlqTcpM8TnI_0fOvooFP42F8YDl47yB3uOJ0yAxEilZXBljuo_Jq9EmZcFW6wDfVEKFJFHkXbi-T_eBpVPrQHvV9Rk7JEb_utw\
        YJ-H-9qmgJSphEI917QJ9qj_C2DS5gFH6iQgP5ls_hp_5ZVkjfzOby3sZPHRvHU4Z98g6RDXsYPoBpVYe9eYU3oNu3fbPZYmbI6ug-2tSdOA_ZQj58zCBtQA
        """
}
