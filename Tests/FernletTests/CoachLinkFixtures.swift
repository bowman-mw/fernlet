/// Whole links kept as text. The first three hold random filler and were sent through Messages on real phones
/// to see which survive; they are not coach links, only long addresses. The last two pin the format: the
/// website's own tests read the same ones, so a build that can't read them has broken links already sent.
nonisolated enum CoachLinkFixtures {
    /// A link of 2,842 characters with a "_" at every 64th place.
    static let separatedShort = """
        https://fernlet.com/probe/#v1.RkxQMQAACD0eY0raAdGKhl1lsBovErSakM9uflneIm73mCNQLkU5TefwUmuexLf9_JtvLQILYcIqb7aPfAnIU8Vi4w\
        vix01NSeXRkAJl_gIwK8vNPn4_aI3ci8_oJpd-_Im7_E7eYMjNaGiqemWCfQpc8v7XV6jHNLf3PXcIIUKtTKNoNT3MY-erl5nFzjKq_Arrfatjlo3R7y1sUl\
        va7Q5IkwR6bThDuhIV3B-TOrqESfDfU6qMyvQeeJXKd8r0_naK8fUb81pbqwshNXMVLDB7iILGgDe4p7B8YCeUwGrCZpX4c1WAdOhBzdcz0IT6_aYpshiMGL\
        tR66oeyf9DNxBvHqiOCS_Pd3tKMHDeSnAdsp6O1pMrj6WS9FFoWayd_35dbEJU0kok2HczstFuIf3o9Qrq0C3UiJZQU-f9kz6SSCtJQhUyZRan85-lYw2S_8\
        MpKocTCmB_6E4v2pYRKkeo8Buo7Bx7gqEbiOwlLheblwq__yTZPemEgxYLkJar_1EHGbaMcYzr8KBh0dvcu7YVpaMVc5nYGi8wTyWbPL2W1cIJFVgIkz6OGw\
        OukQlF_fuJodQFbYOA4Y7LXNcnNpGlkHjZEF1l0JB3Kjs3oI37K-YuG6V8ZTfiiagQJS64_KbJBeIgttMchE9XKW8NRkf7XU8VYFBabsVg_1Hqy0dnPdB8CH\
        wI3_PQDXHrK4qe_OfhkMgQ7YB5FwOCT6Y4o0pZ7uI5e1-VP02UCeXAFdENwY3SvQFGsleX1s6Qe9LF_dnQ6knEzE4wfv-5epTbcBs-ygQrpgXAGB36sl-c1k\
        3KqU8KBb-mqCgVDHH1FzeO_lXoApF2T-wc5abatnusY6uAFTgY04o4zq47eGWr-XiPtWKulbBmsTPkecqW0tFO_1EVdklvwO_l880BtRiUJByly3hIIPuD_x\
        2Su8S0Gg1Lc8O5rBNE0AqTv-Zq58mH_gbV2DKQH8MkwaMoGBQtpE0vTE4XATny0wFJrXRvY-taOT8mvppa9cU46I2gKYUG_VCvyLCWkSNmrGhhXmH0sInMO-\
        KuheuJGXhxLuSPVk45qqoRufU556d1zzowH5_l_QC_QSgEVnHrg0tB2Kq8HGWt1aPYKmrfQgOPKbO7vkPIx3cz7OFiYNv6gk88ZhKG_gqBH3jTcx-1Wd9Clg\
        BYSD-OEAsUtvROc81pQBdrI0Y2KJmIP-XzkS0OiHIivBvV_tJyhhkT7jFIpygSso6u_9ilVvfuiAXVBMBoAypXUnNro1LssNHSma-jyDznucjo_0GW_1t6p8\
        pbx-lIcGowE8oSjll7pY5XSYUXo64MWL6XJUduAU8DK0pa6mo9xuuQ_G3osvEh_CbZoktwghkhQYa_no3h0PuqKz54mM1xoF7ZTbjBKsQ_1LwWIEG_MoRS_w\
        RHpSd628fQjj6FIXLQY-ocra5JY7lQS3Xy8l-W6qebufxb2c7GooIpLrObndlK_XsiWFAWPTZQAf7cIvkQGaYLqyn2b0ykYhutkghke-02i6E3TmiOSuOIUe\
        KP4HaH_KJ254b0S3e5zMcNRfdiIhJfe7QkAPGZ2lOiedo1OWWMpvzD_9K2e9q6KAWcXq1Z_iRs_2VLKAb5iEyzyoJLSMFkfjFen5wIeqGGdi7xvUSeC2rPrg\
        XI9ka9j75Rkcdf_prfBpVNqVVk3vch0vhPaIYg14XbXrPLeHpntg72_eukA9Ohf00aLn1_Bo4FZs_C_3_JyhgqnEE2C4cS4LHIdCqJkSWqJtf1tuOIr2_RHV\
        zvdFdccWaiS42UHKXP8doX_xuyjMaU20_BjQVBaNLp9F4ECfh0lZfgsSslzmI7mxg7lRcZMRMd8jilR81-XKkG_5oqQ_6E6Q7kRuilLdhkbKe7u5KWtfUdRU\
        _OUhbUvvt5I-wpmloIdL94C_gqGDOP_cBEJiiZvdu0Rp1AEhaYWhF376JnUvVduPGl8RvFhUniSGsTrhmDKAK9KIVLDu2b_LvAjChz4m18N8QFGXOjIbUdsr\
        8OKdmm5TaEEsvLrjQ_yxVqwoNXi_C6RdS3tyat_Xw3Genn2AQ_k24hMkssLyWsjEWWVYi6Gdef0UMFRAY54Yr1TL_D0uJ66zOFlORG_9KOTBOzOwVtp7F6gg\
        1YXbJsQrPQIF2Rj9JgoMsHfLncfLS3LCvK8rnjzIv1y9sp_d9r7yTSqkeI4TAjx3GpLC4hJnBaTh4ba14JZ9M_qKDmfpVbx1DKRIKamWwtZUqc_HFWkNac3X\
        RaxJwnEBoX0iIhZpm_7IT2N7tC1IvQy0qkwe-MP8f5j-ESPzzU5nzD_et2VTDYYbi41kig7tNG4fl7QxatJHI1M9WYoRgt6bLEu9g3ZbVmfV59MUza_gxb_n\
        JrpsopbsAxoucR9z2A2NTwVpzk3CPcLobFQZ_AUyE42nIOwoH8_5VFb9GU6Iel_PQu8ah7gvNEbVSfPM3GhZUsKyM2EgvfuDWGFKNcuEB-bCyNRTgARD-fPB\
        NSkgUT_DSCqZZK05y_tOzxJPTJsE2DGPL7RcHPI7IJtEukjKhCH8OHyjoSQ3gKpsK4hSYL_GsvsEBQoSpWbujsmNBjnEg-gDiJ54NB6BgrogazhGafgvZQfL\
        lAF3OxJqbR-eMw_NCrEHWbfAa2xCSeQHMW8JvlPgSnUEvuyfxlIwTCTO0ku-QjGFfcJSA9F2He0guD_QIpsRfyKba71FaGLXAYqkexLeUrrMe8faRgz-4Cdu\
        3Na05UfX7b9KTNHsD19ST0_nsj1PIq9Bdny4vAqMDSd7Gu-J11Dk4zGwDrcD7IVqltrWTB5PPRzqJ1I51P
        """

    /// A link of 3,458 characters with a "_" at every 64th place.
    static let separatedLong = """
        https://fernlet.com/probe/#v1.RkxQMQAACgt64jonQ7HHz3qkLL-_dSf7a4Osp7KeVEHU-94KYDZWcDU7jrtYUCAj__Vx7VNNjkLJieBaPnXISmeQ6k\
        UL22WePPwwavAvw91npkPvZaJedBlbJwrMlKPS_cacoZZ5aUQIL4ukmjPI1c5oAweKNI_mPBJYgpQ-QvWbLcPRMXUtH89mXhlWMWhT_UyVAwlAdo2lkvzhls\
        zqt5u5wW6pgkjLITz6iGVUmO93i-Fxo5LdUKrMl5i5Q8ky_nPzR4ODy28B9XTc0h1x68xgoP9vzYRc3Gz7Ax9CcjR2YaHxBxK4HszjTlK32-sr_JzH_BC9RM\
        zCXYKtURc6D9O1XhIcdCjR7t_FoVFjIg6gFPDMwHdP_w6wBTKyXyjy_xbx3P8cSqcH1KuQrmjfZc9NfhKrksv_b3ZvlRUPWSyNCEnsoB-qXKTPA8xaOYeG_l\
        T85VDOx4tQ8-V9CjIpA_Dash-85bKeOPMtrC65JFKN427iGPO_BU6vemkJoPq8_iDF7b2awPLvoEZ4zYXLxmHeo324fQWfprkL_7i45z5i9qpmfHD3YjaEeR\
        tTdYgO_4PoAhbZqLxH9dB83Nj4MzX-E0vGMIb4BdnR-t6N4NC14Vdm8S1Gl4deAMv4YGqC_0qc609BUAPsFVQc7MjUqv3BoJZo8fWLITw6WQLTx5XVnvAZs-\
        6RhnnmY4QCmXgE_qnAdovXPgE6mqJsPSzaX2Qo2y2GZuwFi8EaqVhmMOCF-QRNIfZ2uzNbmt6asbT-_iyfKSCODQwKOH87cwpW-1fJHXP_rkShXLJBOJdSoV\
        1SpE0xy3I92T9ohY2yZ1sy_SmkuOc2XzJHgDtNAi02u9NJfrEFITWPv2iMUBxVKjjlIvwgw_KduSPUNX7BpH2I_p_fW63WyUnhTnxcYLZjK3i2er5kKtuhoJ\
        9qaAmo4qstpNHVPYJt6pySjNSypiMX_LDVM49SSzNm1DWcV1Ux2PZvDoe7eKdDXPz6IlijRZbkhSlbUMv4uePrlt18INfc_q4PZjCFsxB_0vMcqLKAIqyFph\
        YtT2fqfpNu1DB7XRWWSzbIfXZzSq3jXTQRcN2W_05EBr2skRYhbBYxvIiSkbE5rV1tSVmFDf90DVmNbc7N0MwQbP0fjo8LdduUL9Td__XEfJ14lskwi2u5ac\
        _l-PWcpo8rNP7JO5D4DexVrfgl46fh-t9IsXxxSs4xqwkY_t09DVc26nsczMxTHpzOhLDZTsbyeKE8DSDkNJGW6fCy-YlOM6LB2-dQSCnT1Blf_HXV9MzpGf\
        ka739E1IkP0t27FonaQU67n80DXtUOCMW4CR4B4BBO61df-nVI7n4b_thsmglRAsmHqglbxrWBeEcu1mioKSBwRAvIX3P-olRpHpnoGYyk4ZOo-klhFPpy_8\
        pnihOO687mjguEzxpI_1STTcMXV0uBdSzjKiHQEI7vns8DRm8-Eg1aQL7goadW_jBv0rJth7hvU5lEwfPLKAn5a5uyg8pDsKPqKzUJZyb5ICjqy1Ae0MWblg\
        mCYSKC_0OP5_z3zME-7ut-8os-ca8_0PHlGQ6cnFC5VvVQIAOf9j7js1L0_wF2Ohh7vPfp_qlNlJbMhcyBJAtrMmqlyw7kleg4Q-z4ZpK6YcrXWkKldb3_5j\
        q_JDmyeFuSRJ9__DNIerHh7dAMCbieCzObDzi5LIO3dtH5T1u08cnFmTsVuqj-Wqib5Py9I7piC2_n_pjqRCnKUXEBOhWjyZND-bbd6pOskJvzgTyZsKLk3R\
        ptKJQatk1N7PBKcgus78fq_wzh2Rcpc7yeMBmQih4aoeV6QBbiMoS92n8G56ECm8H-BJoi4jJsJmbkI7-IwBnS_1HqkibpIImFThA2-2jJre4miGL63388ZG\
        5lXp63EG9DMq9rZfin4Rok7uuvV020_hk9jFNX35zVvDKDKiNB5quhpLcsQhloXqLz802GeTV-xo6bcC9g6eqJFHUzRqZQ_VHuc7MXlRzuqike1Y2wZJyDJ1\
        plAG5X5kvxvAJd2WrH749TCyRtoaKtyWq6LBYI_nGcYSRTxQcitwBsdyAVOUOuCGG30tn3I5ceand1w8AWlUh5QNCB2NgaCkwEI8Y4_TGxHZjcPlgPEcaZPm\
        SkVn5hVMYvmhwZw1mFl_2AcYLtVPDoWN8BPIr0e22R24e0_mtWT7I_7kirhoC3ar-4cPSYC8HYFvp_UsgJp15vaeJQGrv8K9Jhj1lEwJJI8EUu_H_hvelbJk\
        wlQ563btZgwrdNcIwnutNyfD5uV7DIziACeoG4C2pSbVYpCNY-YfjX_2l6AvwCoOBrpS1u41TRVUIT7c46BFP-9RAnEEFp5X-UJ_bP9eRa40TchTqYzMFl_E\
        egM58Enyo8qZnM8QHh9lmbcpyrKNdRp7BaQgEe4HmYEDUS3nqy588st__u0UNH_J_e1DHDqiX-NK_96vZ1sVZALAysKw2_JJNXF88pfqzbpG2tJlJrlwCEbn\
        3rqk5S_s0pu2YpmnFKIKcQgRxOTK6fSs0RKyLeVdkMTtkJ0_CokhpLAgoimw6MAMz5wcwM_lIBOiMPFXbYXuQfDdnR69mzZn05HKD3LVLkB_HariWw3dvaDw\
        QJ3pntLf67Cep4_NZTErG-jqxAHbxjiCTsYPWBYfAXHgAD-O8H6mwcguuYGNP3WshRjTFQmsf_94OR_-W4mYWC6eEPscztjbP16p02aTpgioRwkVTK_RdUJJ\
        nx_TzG60Mkf44pof04HO3a_-y2sIB0c9pfLVbh0gpjex49pDswgOsQG-EXGGCDGty4JrgYG1FcPsZLErwBcIhx_3qL7wWS378DG_h_7pniunBEA0dN0vyG69\
        VdJIOdcfRTqMRDjOeZ28hiTweo7RVn_4d2wsxFWvUDeh5j2THC3rbrDCjc7tXyK4xLjE7n9Wt8PoqIi_YIP9lekeE35SB9_OPSzmzqfEao6DLuZp_UPR_wlW\
        bqtQRAJQX1YHQzyROtRP5RnBlNi-nAOJIQX30v_uMn6yD32aHicpzLxnkFWUnqBazkCWqYIq7eR9CXxE2orkLQjw9-IInYB4BOCjd2_OVXWqNy_tTQU8qMg_\
        uyXC2hFjVGh2Pf4rjKw_qCBPf6Xrl-vSaa3QaHCsNoLa-I_5C0hsK1mzXLPRpIrkG6WvLIf_QioVa-1bjv_FrNxt1gJ9sSMlvoXw_ADu6W5vfc_8UHlb9wY1\
        E7I-9wP9eDYUVhIMeLiWQwpGP7tUxb_jzkZRdTckvmYAr1JqNlCezK_ojEJLm9wTDz2NBBSWnq2cr4jrCdrB_2y2tmhK1XWinavNf1eZC3YJWpgWM3G1P8_G\
        oHAjKMaL4_C6ENMrYz-ivRZbwQoAqtSvVHWFX-GXu20x2EVExXrzoICe8UCGY6_3D_Zbo6oVUaaD3KCcynjwMQvzV0u5euZ-0q
        """

    /// A link of 6,170 characters without separators, which Messages cut after its first characters.
    static let unseparated = """
        https://fernlet.com/probe/#v1.RkxQMQAAEf0RxFXWwnlNwlceX3CqRkXtIvFzKtjOOdkIDMAXtWaK5RaIbst30eyoRqih-FYW94wzM5rx-XMvZoFNil\
        nGqrBVBi7AawUGuAa6TK6oxeWCSYT4xCIVtFgjGQxEnbNjEomH66n0y9Ic2zYuUES-Y0gk0y-j40IslWXcPCEP1MsWNe351Fee02Lvcwp-af9IH8uu47YBO4\
        cx4ylfdcDN1MuPH4o0NW2C-cx-YAdwXYlPDwDzB0AJxBhjcUbbh0K2aDbkye4oVxDkfdjJmVK79fZ7EQUwRmLbvdK_kGqrIeuQy7c5fG-S9_9TRirxc3zAma\
        xuXYDtBPUoG1hlUXBGhVLJU2UvSqSUTqK282fKe_fDnJugWgERhORMciV3TjsWUk_rMdNNjgZE9NGeBZImKmFs5gbu36vNDYDkQYZzE3Yc9QAkpikF_VzOXt\
        g4FOmYyH5J4HKxw5FoIYOsHOdnL2HUOCaCheMuXFGJuqZ3t2bJiwQvYY8AytBspEHqD8GOqC03DJKJKW_H8OBeWItSaXOsZ1725koLbgMr_qA1saan7B41Qr\
        Z6kpXOCYORPoy7GZHvaKAZvPFP7HoJQx9-LxkCKyMsuCvHc51eD6eEk3Rb5X5eDoD4SbhKzxwIjSvK8nMxcDjdCX8jxHmJgK2y0YiUgQzEuoL9qYOwE46hLV\
        jhMDI_zN39T4uLsDsp30nx8vTE3EGERAtzmyp3Ht7D-0BMwbn_HNFRib075PU1R2i5enKW8fFU7Ld0gzNrbmAk3XcWpFjnwh4h7vfkfzhVirx-084T3pMhiy\
        SHcTs6sUX45ZLbzi8XpJFiaNNLYYSNZZefTCl3ZqoKwaWPv6Up43nMT6tz6TLRArOnIg6eMPB7s1qUgSfgWyDu3j_PWIZz9SRUGU0z_Jd-SaUOaQQ6A5vHGP\
        15rRnG3dqsbQLl0gan48b3kW1r5S99EoR9v5cTvDwf7JqKidJ3zoY_4lPavnMJrLW45dIhE1_dobgrbEvDFUqgoayOK_9Mf6KP2wEPJkTJC0VrtZSFfOOck4\
        DMtubddAXRArgWMLvOwFznOz0p8VTPFe3O4KfnmF1ovjcrXGmDyWXsWxUbMP1ONLZBsx3CmpxOT-g96Rc1SXZDs0dG2O6jcOTKQYtgA4gUTTIH3p5qhZaWi9\
        -HBpjaD9SIEQ5_eIiKYdEpZo1xkdoAKs63PRyf3EXVQqal9HroC45sjy2ROsIYIWD5AW85fyHDGsMYnBOUGRmxebPqTa1WgB1wI91QMXLTnoGMbkAqEvOSyW\
        IYoEGkQ0PQu3rRG5tYMwW4BGnM5t9Tnz9zG99IARnPwO-PMTcVRPTmITX410JghiAEt9rUPPHBXSLtke9L_MFtU6RXoP02K89EgMhN9AVabgD9EyFcrnRlvv\
        a_Bv1z1NC1jLTVSBZBu8A_jYPH6V9Psxk03fgU61lxHuO-jNkoxFInF9UfXX_MPNa8Z9u_cAGTg9aEDgjlv-CauyDoHiHPNkxpJU4zvKh7l5tFqbgstdeeYX\
        Q47AmNBRGrnbGzKQYGJHgnXz5yzBOMwXQEjA7SvAKs4gWGrWRlXZmvmD_ykb8QMJW18WvUw5t-txkYGE9VQ87VL4Loe_mb51kgigXls3vK_csClX9ucrENld\
        td0aIqVOa0ZTn92ZK8DbbfZydhJ81SDrN5fdGQAUmsIqAwW5rS0x1oXX9zQwqiQ0-PjlLHVQfB1vFcJPVsLGqmuueAFkLQ2xjrFjUL8RebwAfuV-R0hRAIj2\
        xZ7feUmA9VBTURWUdLoO85fnw8veuAvvNcKkWJrON-SnR5Pi1HVI7149B1Y3KE2k17ia-spq1qZw1jDu0GwrTjPF1DLZabQT3mwc2g5P-y13nXTB4AZzmxXH\
        TLVbiYm1vqgSdABqFg9XPdDf8KsFygNfTMtAQ-dwQdrytoMANuPDH5wRtnseRtcFyusDs1MqfmysnacVUzYlmXKJo4cELDbtHHqN7j-eUOqM_pYN7Ow1_e2J\
        cjc2YjhsAekzx0NEzUn-ndspKex8uLOHrpt-bi1UtdTHRLW2Ef9LGaubsoo6g28eI45me2d7mcdLanZPWlexh7GjsMwcVOLu6Qy-5N1GPE4V1N5XlDuz6oYF\
        qrPJ07zL5V8m5M5I0nwdj4w0ovRWuO31VTEyaDWnuz6D1FeecHNdh1n-Gck_9QZuzh5K4rbWfsdiikPCnRVf84VI4ZM-me_mkWTFYfE-PW9inUACXFxuWL8g\
        rFhB2rOQTLZN1Is8tM5yGLHHJ9fRaxHtJ_WJ5iOJNhQQf5YfPEgDY0TXqu2W-Eec51aYkhlyr-hfMBhcG34b6Uiz6rhQQgeUhhYULgSWR0JyVJ3xG-nqOMpX\
        ecwKOUuDeKscF9cE9D71UGTXbgQz40yb5hIvRTUHGj6S1Sj-aX3suYJTn5HOIb98xAZeEKNQpkp0DwtLcENjP-Ka4vHrvKyOKfwYIz_FxhuiGg9fxHQrkUrO\
        QT5p-T3kfQNrhhbIDKPjcvJ2_s2d49mj7FZEyQIKD81VFyaEXOmaObcFc71dI4qXX6JrMgS5Mj_HZ_Q7f9NC-3dDaOU7cAJqInsmhyU6GjhJjoIu47RPhALY\
        D-kyB5kACCSyoJ5HvB22EFDgGSlALKcz-tIdcQwOaQ-K28sNtRLSgNNL1BDBYZ9rkJ8TDo6SVIXqEOHSAroYkDC__xPTxqDb_BzT17XLUNd3X8g5MeNNlvEA\
        vz13GRDG8dkSTszInugPOz1oM1_xVfJEcdohI9AU-orYpb03KPQc8-S8eh-Q34uRG6AFQq4OOKlIJzcX26W9gnWk-QXH3HMxQI4I6faAsoLqjglal7BUObJG\
        C0r7UCb0vKGaPQTeqGrDVbb7Zwgd7ec6jIWMH7KyaO-5NjBOKJ2Cy4uzU29BHIb2wPNsH7CoLQ6DvVqY0RIWiObCKsbxysIvULSe3ghF5e1liWRlGHsLQHYN\
        VX0UADthMniyHS6Ks88FbGHiLTlH8WHoRL6DzPmjHx77Z6WwWtCvPZnXshLJMVc62P6JruCRK7A3wQvzd8UwWY9aaFdPi4ftbBpvTxVdwlvfKoGbQMm0VfJ6\
        EwQs1dqtQAS7VVg4lGxxNoBjnilSvFA3tXY4AG9rzfoixhD9HmJCdYhVkjzwD1SfwqvwLHVTdk96guA3wMuOgaGPjA0AlP2fA8WKuyOnLIcfg73fB-_4t3DG\
        _p6jpzQzhx3MSj5ONAmWo2IieR4Ns8reP8bkKuGAI_0CyCHMaMdsWiU9j7Z8hmQYn0EbxvN3oMIAal8oaVvOd52ksz2ZtQpPYvNV44mnPgf6_3YngxV6h1Dc\
        zLK4hIMlWNm6adsTzasa0lDKLkk8mm_he8dy5dvLpWplMCbZrpECI5gA2MQ2x4dgX7Y_t8CufwIJI5x6Pfp3msHLHq8RADvQ2F6EjT_qxMeYd0kiBSn7lXeR\
        wqqOQiwSdrxyuJTtLXp7_Tqz8cQcfToGNY6F8GkIizm0829IsKUHyFF0yv77elc7s1K7T1rC29T7S4JvBwPpcIdhzLpDRrc7Vvra4AJ-4ufsU8prVNobuBuD\
        x7EA8OL93QOwu8zGipS8FK84S5FjzzJAfGAUkcDNR6GHm0PVe0ADLUxzvNuMOzYKdbo3zHFBEBvMtgRPsAMzyeTHSaZd7svHoR3qclohpJuClRitDqhvYNr-\
        VDWBHmbWi8kx499-jcdoMw3IF07zPwd2Qlfljgr9F-YgY27p_wFoMv2lFgwKxHZjqx42DtFe6BAJn3YZUUkN1PE5zE2Q9Lj5jGKaEmzyQx8GXZA3RE2y2zU4\
        mzrQEqQqeCCrb4bRlJjAH1ZmLM1clsmR90CJofLIBNswd87enzJdtPva8m_rmc2H9j2qj0ewEyKG0UVsiBRXRfIFA5oiZK40RyuB4oaS-RM5ILcxcXDmgV5S\
        ssnJJeYcJ4uVWHfxAfKE3xy59aLpkxQbQ5H5Zgejz7TSYeFWkW6AFVtv5MT7wGqmv9RUJBAENwwTv_T7p9JhHmV7zXNzpSknw3uxNWHQR9xp35zonVWia5V2\
        IMDz0RDzGtm6IIxGxJfe-3ZKkeBpdXGZe9MwC7HPxthLatAOhiPLdpZ8M8D6O8LOD3KybzveoRucnybbhHs8QaTMmXGUXfgCtgI-KKTHdlqkF9_SxUL2O-8t\
        -VLs-fiYpG3gsI_smDnZhD8kn9eba0qcptryrA5QPPVOQU9cGTO2MDL7iCTR8KPNCUaHEC9Ps0yomFlEkrS3OPW2ycggjbdnvVxNAEw9JJEKA3BQR2tfQ_Om\
        UlIKcKEDpfvrGI7lQyhBS8g529yRNTj9YipDvZoh_kt7M218sjWWsqyhD3n5W5SsVZY3IZyx9ciSlS8NYbkNbUFZmpAPBgvITD8IqSCYn_FeseviBueFiVGT\
        7uXsv4JYG0NNJunJFXmuHeJ7bd5GJDRBKnM4Dh1xrR7jCIdiXinSKs7KCW4CIg3yrusU-nOSFWNNdn2CBvPqJL9gsN2h5aZ5y2ceUM2ndyXgoH11E5K9f5co\
        JiyK7oYgInE4EZJZ5j6ylMo-xybcCV0cNTJjDmUPitDa6TF6Ha-Xp20M_S-5vf2eevr7ZDelY59Cr30Xsh1aRLHE7v7tRutnAb53pPMZiHQBpjUMBg0gLvgL\
        85cb-WmbXad5-90TidLnPEAgp7Ds3gxTmlDVy528b9ny8q8GgqwP28c6xK9qx8jUW6DGjXVcjMg4DDqjqiiLC5X5i39FiljgjmfNsL75b7n37BFY_EtZkLpd\
        b5EUyJKtcz4LMQJljSS3jvNmbb5fx1nwRu9rJ8J0paY_Usn6QFO75_8gnvESM4WCkPdJ9PdN_qQ-TX6_vuM2aQwnPY7uU4mGW4-KIJRXF1iUnR38Si8MWGsq\
        1ZJ4FsrEc1gnhPTvDTT3wHGJYeONTsqrsAkzxbxU9nHucE1VEYduAOfXpEN6JaqH_BJokFmIYmX5Oztc8EhDBz9mGBONM5V38Iklra_8xwkmUa6z9NvC0uSC\
        12WCZvqdA1DfuBzAsMMsJJgXBbTY43JFDnvT64gQ7fKYRWLObG4Ie2YevWl6b0B0hgaJmK2ICi3y-yArxJ5QZVtZDE7bhs8p80OMP4EBtDczbCPx-B3YIlUr\
        6x_kfWbS5eYlzBZUk22fZTC2fyAEYS8GkTKWc1UHStGBNfvuvdRj8zWr6wPj-RpcYRSEpdxJvUZFRjzNuoOE1iHjK-kZvnge-4lPb_GrzEhxrdywZJy9kVk7\
        thLjmX-j4wMIcLuu3Eu4iKGSc5OiODezDrQQYzxc66XYV1Rd1OdXVNYjIYMJsjn48QRIsIbMN7xPfMYEBDAupKk-VtJBVb2qLC7wRJJ96EDjGqEaMKANCrBt\
        ARzW2qe8D0UY_fRIefOi4iuZURWdnARY-jYbWIPcrmE3oLOcPhrAryusy5b3pQUFBECecU8QnAPFNrZQSYKvkhQlEW27UZn5I648SeEW-KjR6lihllojhEUX\
        BuLQy9g6rox6AeV-1mJGrg_QQAebHIF9ghBea3L_Pn_A3ZGLstjo-SGPq603Rm0KKQ96EicPEnTIMb8PkPt1RmGgLJS30M2VzAxSFhBrhTfxcrs8BbVnP6NE\
        MJbcyREtfAMTWDhDjEO3qqxRU2qh1xYNsHNBH-fab_4TBZkNX2iHd4wnp2rYWw21-pD1Jis89X60L3lGJIyzTl6ORy_4s4EyDaC8knryFO1nh28r685MpiZ-\
        1pb_BUoYYYOdMvnhGr23Ep5IiQrO_loJzK6fHMlfZlWVElot5cGPuo-A7Q747PXU3dCqkO2hbgtqoGYEsL8XpKg6mPfnTxxR2uQ5AKJfjpI9-MIKrfcVDpPF\
        52pk5eBrHs8yLMcKs5ScDiWd5_AoArvN2K1z6HimVe3j6fdaWLqBMY9_nJXJW8Y1QXvfSygTTUE6H-Zud3dE4P4OH154quPiFCtlLhhGm6Y7LX_h_L-heq7N\
        sW8w_CTXmP6lVBINKGTuflYd0Ion4SYDwZhNnEohqBVpq53mbsyMBies62wmDAQ5qp-OPbglaFk9ys_ONx63IX4Q-I6HSjPrhCXjYAZ47lIjMFBloyOcKwBy\
        K4H-VrSOwkZxMwHUamac8mdaut2FMmLR3QxI-5qIYB7x2F0XCx
        """

    /// ``CoachLinkSamples/planLink``, as the writer wrote it on 2026-12-24.
    static let plan = """
        https://fernlet.com/plan/#v1.QwFQBqMhSzLLlVRNc9owEP0rGp1txjYhBG4ESCeTtsMk0_TQ6UHYa6xBllxJhjBM__ntXisGGNB_1SZKf9r232t09TR\
        VLCzreU57RMb28iSajaX8eJtfDWXgxjyfhaDoY_hNHxm0Y0oJKVgOgHVtLngOZKl8ziPgctBdiej9kTXK4R-8m4kxixJcswbjwcDYfJ_xVUUIRNsH3kGytBx\
        EtBKMOm0eoIZN7jffX_RgrcztkPYr71b3MoMnjAU8pt7MHbG_dnScM2EgoAaM4Uq-YOEJdMrxyO-WQqVrjPaNcUm2SjsDKbNMqNXtDM-_qCUaJOZP_jYaDFx\
        1en__7scubuM3eWSwNFWqgV2Ec-Z2xD5AqmeHhKHKiLa76uKgr0LhD7ASB_ZsttWhyh0XPwbxcHUlFbIEvNsxW0pPGAvsXg47F0XVcu8U2UKUPppKqFCG2hV\
        b0q_XB2sap4xmTrA_WJOhi3rvSqZ5EySDFgmeN7x-9ptnLR2HXumVfXg1OybO1cB3QJf_FXaBTwcS_1yi7VabyIlm-KQtSfKK5GJw4Eg8B5hU88piWSB8gVB\
        DdqrWRKgtaOIS_QLi0itgCSC6U0r3W3QxNkWW96jwiASwMYrAyzon7UUv8O6BrLl1_GKtBrmyBaMut_cFG_OmbqMGcnQbfAk5MCt7o-re_ObQc6u9z_z-5o_\
        F6DRHOVS1LH8kfPeEhWXS6X_IATRavteFXRq_v08_aiqszw1JydWhx9aZanlG27xL90ygXzuPbNaM1cU37jEvmme_D3KceNanr5ufVmXKdMZVR-NPDHgi8Xg\
        AGbfN5TfGqJ95fhDOT8mk8orcFAbimsoE_hOHCIgUpgG046B65A6h81VaMa1KqDRpztevCfnJoRW5ombSAkj3iYPA9gnVnLNN2_oQRPd643Mdd3sPPNllyGc\
        RIm7lqTkZw_QTZjFtycOCYBOwqb6_CmAUrUliQOsjnw_xM9_AQ
        """

    /// ``CoachLinkSamples/recipeLink``, as the writer wrote it on 2026-12-24.
    static let recipe = """
        https://fernlet.com/recipe/#v1.QwFSBHAmWGDdjZNNbtswEIWvQnBNCxJjRbV3rpMALQoUqIFuiixoaRwxpkiWpIym_QQ7VM_RiHf1YZlIHsBaCCM58\
        82bm6ZmWRpQ1XT5TWdElvb5LV4v11e2MfyxuZvPb_bDVbrPN8lk7POqWMatEARm9EQ18Y3RnXiIDnHTitICQ9M1FS7zH2Qu6KY2wjKuRm_xaIo-PxDmjLqoJ\
        QWOn2laazRoIOnyx8oVz84qCSe16bVWP3qJMu0FmE-gB3vshd2_JoNPGetaKkmMVG_T7s90N0piEXCQVAq3xa-MZ5jVpcynAt-gIgoDpfKMVO4Js60z_AaTG\
        qGtGf7YCL8MTZjPaatnVK7GLTveI5YuRmp1ku9bXSA4GFRrwMbV4Byp0DM34_CE0n6Hd4gCC2CogPptzHTB4z57FQH0PTo9BT_1-VPMA44AmXnpcYtv5V49l\
        _Ej8L_JSz8_WMYKWtjLVTvYtOE568nej9hvvQLIX6wi8Z0rEbvHMBvILVQu4R8CmQPYD1B_F5BQ4xVpjA61TzqngDugB3w_i842gw2q1okgjd5AaXTVNZB3T\
        r7wP8gzJAf41end_yKaBri6czHPcNRG6GjZE2r6NKIrshFJEWOFC0k_y0to8qh3kUBmX1td6PA4dJaBD_anBs0GCN0UQGgu9gbNJP-ADO4wj6Py8-_AM
        """

    /// The same plan for one trainee and signed by the key of 32 times the byte 2, as the writer wrote it on 2026-12-27.
    static let signedPlan = """
        https://fernlet.com/plan/#v1.QwFQByL0iEOhlVTbUtswEP0VjZ5txnYISXgLSSjl0qZAoZfpdBRrHWsiS64kJ6QM__96VSXASSqF-ktZHe_bs7Z6mmq\
        U5PbyngtNDenAc9XuD1ihMjjrDcH8U98PeoN0O_o6dvENGAKlYAoq9YQR8CmmlTMIf3DIyS4PZqn3tSqBli3-g36iG2YBz9xp1ep5Ps_d6MooKVkykdXuxwK\
        i_flh0d2xHO2tPTw-70_vFcc7vAxMtpLsG7IlvQwY9JCQC1Y_K7R6xMIdmFSgqb5NpE5n6O2CCUUW2viQU-aY1NP3Q7S_0xOUROyvCiUGj3HcCA66__vu6ru\
        O4ydeOLwMlxkC7YRzVN-uuINWKo7EX-aAdnlp4qEoweENsH4F2IVyaP0Gj_h-DvKtaksnJAJkbwKTSkcZu-xFD7Y-msKn3iV14GDEMnZSVl6HKjq2nuKz-tB\
        Gcq_9YDL8Yh0GtZLXTAlmCIcGJci29D7XG2cNHI9Oze6vPLR3K_edAO6ADHN3RhLBwr__HKDsJjaZEcOwpA1J8oxkv73mSGoOsKkRpcO2QPgYoZYsdWWI1As\
        wxCeACOU0cTmQ_TGpt9hp1QxRFJtV0o4gEsDGIxc7YJW5FDfGPgM6E8hNhnQE1dTminXDSez33zNRj_dizBZoMnWw3uTLXd3xuvPWjnces_p2Ol9wgUiit9k\
        jYkv1bGdbKqYjIBKYnRi391_wUbP_ztPn8tyJ08ry5bUzqtSWerEXDj8SxdMIp-vJ68M801xIRTOzap8kOGOc3X6_NvPTRJkyw4XeiPEWHW6F-GQALtzq8Qu\
        Ls9552GuwGG2TKV1H5PcuED9UNiAMDw4p_SA5sLsDskTOAsu7akglDCj1HYb53vds3Lq3ILy2b5lCwG1wM9Yxg31nHjBtrKdKl_n03M9Rks62FLDsI4CRP_b\
        JWRTNwBHzIHfk88JQEnCodrXdMAQzSOJB5SGq0zhITt_xa939iic563JqP_l4sPFx-uyk53cdn4fdz91Z-NyJj7enM1PdHE-OL2q7rrfypPL_qbl1UqUx3z-\
        9_spPu1q4_kAcnWd6Np_8HPi16fSbpPeHiJ2vRccPfwA
        """
}
