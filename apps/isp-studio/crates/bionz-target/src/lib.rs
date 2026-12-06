use serde::Deserialize;

/// One camera body's public addresses, read from a bundled TOML profile.
///
/// Every address stays optional so a profile can record only what is verified: a missing field is
/// unknown, never zero-means-unused. The emitters refuse a profile whose required addresses are
/// still `0` instead of writing physical page 0 (E0647).
#[derive(Clone, Debug, Deserialize)]
pub struct TargetFile {
    pub key: String,
    pub label: String,
    pub addresses_known: bool,
    #[serde(default)]
    pub ec_is_u16: bool,
    #[serde(default)]
    pub avcam_sha256: String,
    #[serde(default)]
    pub ec_gamma_pa: u32,
    #[serde(default)]
    pub fc_gamma_pa: u32,
    #[serde(default)]
    pub color_a0_pa: u32,
    #[serde(default)]
    pub color_a1_pa: u32,
    #[serde(default)]
    pub color_b2_pa: u32,
    #[serde(default)]
    pub cc_tuning_pa: u32,
    #[serde(default)]
    pub refadr0_pa: u32,
    #[serde(default)]
    pub color_mode_va: u32,
    /// `ORIL` header words at PA 0x035C6000 + 0xB8 / 0xBC (the `av-cam.bin` image identity).
    #[serde(default)]
    pub oril_b8: u32,
    #[serde(default)]
    pub oril_bc: u32,
    /// `libObj.so` `EventManager::push(Event*, bool)` VA and its 12-byte prologue (lowercase hex).
    #[serde(default)]
    pub event_push_va: u32,
    #[serde(default)]
    pub event_push_orig_bytes: Option<String>,
    /// Address the hook trampoline resumes at inside `EventManager::push` (Thumb bit included).
    #[serde(default)]
    pub event_push_resume_va: u32,
    /// `libObj.so` `dmpNative::InternalCmdUpdate::set_data` VA (pre-flip render-thread hook).
    #[serde(default)]
    pub render_end_va: u32,
    #[serde(default)]
    pub render_end_orig_bytes: Option<String>,
    #[serde(default)]
    pub render_end_resume_va: u32,
    /// `libObj.so` Sugilite PPF display-transfer submit VA and PA->VA helper (Thumb).
    #[serde(default)]
    pub ppf_submit_va: u32,
    #[serde(default)]
    pub ppf_submit_orig_bytes: Option<String>,
    #[serde(default)]
    pub ppf_submit_resume_va: u32,
    #[serde(default)]
    pub pa_to_va_va: u32,
    /// `libObj.so` `pViewManager` and `IdGenerator::Get(const char*)` VAs for Live View vs Menu/Playback detection.
    #[serde(default)]
    pub view_mgr_va: u32,
    #[serde(default)]
    pub id_gen_get_va: u32,
    /// `libmpr.so` `MprIf::WriteStill` / `EncodeStill` VAs and 12-byte prologues.
    #[serde(default)]
    pub write_still_va: u32,
    #[serde(default)]
    pub write_still_orig_bytes: Option<String>,
    #[serde(default)]
    pub encode_still_va: u32,
    #[serde(default)]
    pub encode_still_orig_bytes: Option<String>,
    /// OSD framebuffer mapping bases the Live Picker banner searches for.
    #[serde(default)]
    pub osd_a_pa: u32,
    #[serde(default)]
    pub osd_b_pa: u32,
    /// Movie record 31 S-Log3 EC table, Movie Color Mode B8 matrix, Movie CC tuning, CC output.
    #[serde(default)]
    pub record31_ec_pa: u32,
    #[serde(default)]
    pub color_b8_pa: u32,
    #[serde(default)]
    pub movie_cc_pa: u32,
    /// Kept for older profiles: the CC output record is a runtime pointer (E9256), never a constant.
    #[serde(default)]
    pub cc_out_pa: u32,
    /// `av-cam.bin` CC dispatcher entry whose `r1 + 0x0c` is the active CC output record (E9252/E9256).
    #[serde(default)]
    pub movie_cc_dispatch_va: u32,
    /// The dispatcher's 12-byte prologue (lowercase hex); the movie hook replaces it.
    #[serde(default)]
    pub movie_cc_dispatch_orig_bytes: Option<String>,
    /// Live shooting-mode / Picture Profile words (BM-5.1): `PP_Mode`, `PP_ColorMode`,
    /// `PP_GammaType` (u8) and the `SET_COLOR_MODE` / `SET_MOVIE_COLOR_SPACE` /
    /// `SET_STILL_COLOR_SPACE` words.
    #[serde(default)]
    pub pp_mode_pa: Option<u32>,
    #[serde(default)]
    pub pp_color_mode_pa: Option<u32>,
    #[serde(default)]
    pub pp_gamma_type_pa: Option<u32>,
    #[serde(default)]
    pub set_color_mode_pa: Option<u32>,
    #[serde(default)]
    pub set_movie_color_space_pa: Option<u32>,
    #[serde(default)]
    pub set_still_color_space_pa: Option<u32>,
    /// Static `cc_out` double-buffer PAs (`av-cam.bin` `0x63ace0e8`/`0x63ae7662`/`0x63d948e6`).
    #[serde(default)]
    pub cc_out0_idx_pa: u32,
    #[serde(default)]
    pub cc_out0_copy2_pa: u32,
    #[serde(default)]
    pub cc_out1_idx_pa: u32,
    #[serde(default)]
    pub cc_out1_copy2_pa: u32,
    #[serde(default)]
    pub cc_buf_idx_pa: u32,
}

impl TargetFile {
    /// The `av-cam.bin` digest the profile names, or `None` when it records none.
    pub fn avcam_sha256_bytes(&self) -> Option<[u8; 32]> {
        if self.avcam_sha256.len() != 64 {
            return None;
        }
        let mut out = [0u8; 32];
        for (index, byte) in out.iter_mut().enumerate() {
            *byte = u8::from_str_radix(&self.avcam_sha256[index * 2..index * 2 + 2], 16).ok()?;
        }
        Some(out)
    }
}

/// Decode a profile's hex prologue field into the 12 bytes a hook replaces.
///
/// `None` means "not captured": a caller must refuse the build rather than guess the bytes.
pub fn prologue_bytes(text: Option<&str>) -> Option<[u8; 12]> {
    let text = text?;
    if text.len() != 24 {
        return None;
    }
    let mut out = [0u8; 12];
    for (index, byte) in out.iter_mut().enumerate() {
        *byte = u8::from_str_radix(&text[index * 2..index * 2 + 2], 16).ok()?;
    }
    Some(out)
}

pub fn bundled() -> Vec<TargetFile> {
    let texts = [
        include_str!("../profiles/a6400.toml"),
        include_str!("../profiles/a6400_8257.toml"),
        include_str!("../profiles/a6100.toml"),
        include_str!("../profiles/ilce_6400a.toml"),
        include_str!("../profiles/a7c_203.toml"),
        include_str!("../profiles/a7c.toml"),
        include_str!("../profiles/a7m3_404.toml"),
    ];
    texts.into_iter().map(|text| toml::from_str(text).expect("target profile")).collect()
}

pub fn get(key: &str) -> Option<TargetFile> {
    bundled().into_iter().find(|t| t.key == key)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a6400_addresses_match_studio_core() {
        let t = get("a6400").unwrap();
        assert!(t.addresses_known);
        assert_eq!(t.ec_gamma_pa, 0x03E55330);
        assert_eq!(t.refadr0_pa, 0x044ACD27);
        assert!(get("ilce_6400a").unwrap().addresses_known == false);
        assert!(bionz_preset::known_target("a6400").is_some());
    }

    #[test]
    fn a6400_8257_records_only_verified_addresses() {
        let t = get("a6400_8257").unwrap();
        assert!(t.addresses_known, "every packing address is verified (E0802)");
        assert_eq!(t.avcam_sha256, "90d515cfec8b936f1ba9a69dcac462816b880297752a652474d67c4bba39125e");
        assert_eq!(t.avcam_sha256_bytes().unwrap()[..4], [0x90, 0xd5, 0x15, 0xcf]);
        assert_eq!(t.oril_b8, 0x644D_3380);
        assert_eq!(t.oril_bc, 0x000C_EE64);
        assert_eq!(t.ec_gamma_pa, 0x03E3_E6CC);
        assert_eq!(t.fc_gamma_pa, 0x03E7_84F0);
        assert_eq!(t.record31_ec_pa, 0x03E3_C9D8);
        assert_eq!(t.refadr0_pa, 0x0449_0025);
        assert_eq!(t.cc_tuning_pa, 0x0442_D8C2);
        assert_eq!(t.movie_cc_pa, 0x0442_D8B8);
        assert_eq!(t.event_push_va, 0x0655_A598);
        // BM-1.1: content hits in live 8.2.5.7 LIRO RAM (E0802).
        assert_eq!(t.color_a0_pa, 0x0442_D968);
        assert_eq!(t.color_a1_pa, 0x0442_D97A);
        assert_eq!(t.color_b2_pa, 0x0442_E88C);
        assert_eq!(t.color_b8_pa, 0x0442_E8F8);
        // BM-5.1: todo-verified PP words.
        assert_eq!(t.pp_mode_pa, Some(0x0440_7DD8));
        assert_eq!(t.pp_color_mode_pa, Some(0x0440_7DDC));
        assert_eq!(t.pp_gamma_type_pa, Some(0x0440_7DFD));
        assert_eq!(t.set_color_mode_pa, Some(0x0440_8274));
        assert_eq!(t.set_movie_color_space_pa, Some(0x0440_8280));
        assert_eq!(t.set_still_color_space_pa, Some(0x0440_8284));
        // CP-5 (E9246): the 8.2.5.7 structure that owns the matrices and both CC tuning words.
        assert_eq!(t.color_mode_va, 0x6442_D768);
        // BM-3.5 (E9252/E9256): the CC output record is resolved at runtime from the dispatcher.
        assert_eq!(t.movie_cc_dispatch_va, 0x63D8_FEC6);
        assert_eq!(t.movie_cc_dispatch_orig_bytes.as_deref(), Some("70b505460c4644f5a4fa2846"));
        // BM-4.1 (E0802): the updater libmpr.so prologues, the ilce_6400 pair + 0xF480.
        assert_eq!(t.write_still_va, 0x079D_FE9A);
        assert_eq!(t.encode_still_va, 0x079D_FE1C);
        assert_eq!(t.write_still_orig_bytes.as_deref(), Some("b0b582b000af044608463a60"));
        assert_eq!(t.encode_still_orig_bytes.as_deref(), Some("b0b50c46054600af03c9a269"));
        // OSD banner bases: the packaged boot's VPH ch53 scanout bases (E9256, E0535).
        assert_eq!(t.osd_a_pa, 0x23A8_0000);
        assert_eq!(t.osd_b_pa, 0x23B1_6000);
        // The CC output record is a runtime pointer (E9256) and stays 0, not borrowed from 8.2.6.0.
        assert_eq!(t.cc_out_pa, 0, "unknown addresses stay 0, not borrowed from 8.2.6.0");
        assert_eq!(t.cc_out0_idx_pa, 0x043A_E994);
        assert_eq!(t.cc_out0_copy2_pa, 0x043A_EF3E);
        assert_eq!(t.cc_out1_idx_pa, 0x043A_FB84);
        assert_eq!(t.cc_out1_copy2_pa, 0x043B_012E);
        assert_eq!(t.cc_buf_idx_pa, 0x0449_97D9);
        assert_eq!(t.event_push_orig_bytes.as_deref(), Some("2de9f04184b0044602af0846"));
        assert_eq!(t.event_push_resume_va, 0x0655_A5A5);
    }

    #[test]
    fn profiles_parse_with_the_optional_fields_absent() {
        let t = get("a6400").unwrap();
        assert_eq!(t.oril_b8, 0x644F_1000);
        assert_eq!(t.oril_bc, 0x000D_0798);
        assert_eq!(t.event_push_orig_bytes, None);
        assert_eq!(t.event_push_resume_va, 0);
        assert_eq!(t.record31_ec_pa, 0);
        assert_eq!(t.pp_mode_pa, None);
        assert_eq!(get("a6100").unwrap().oril_b8, 0);
        assert_eq!(get("ilce_6400a").unwrap().avcam_sha256_bytes(), None);
        assert_eq!(prologue_bytes(Some("2de9f04184b0044602af0846")),
                   Some([0x2d, 0xe9, 0xf0, 0x41, 0x84, 0xb0, 0x04, 0x46, 0x02, 0xaf, 0x08, 0x46]));
        assert_eq!(prologue_bytes(None), None);
        assert_eq!(prologue_bytes(Some("0c08")), None);
    }

    #[test]
    fn a7c_203_is_verified_and_a7c_is_fail_closed() {
        let t = get("a7c_203").unwrap();
        assert!(t.addresses_known);
        assert!(t.avcam_sha256_bytes().is_some());
        assert_eq!(t.ec_gamma_pa, 0x03EC_0E84);
        assert_eq!(t.fc_gamma_pa, 0x03EF_F90A);
        assert_eq!(t.color_a0_pa, 0x044D_ECDE);
        assert_eq!(t.color_b8_pa, 0x044D_FC6E);
        assert_eq!(t.record31_ec_pa, 0x03EB_F190);
        assert_eq!(t.movie_cc_dispatch_va, 0x63DF_D1D8);
        assert_eq!(t.pa_to_va_va, 0x0649_F221);
        assert_eq!(t.pp_mode_pa, Some(0x044B_62E8));
        assert_eq!(t.pp_color_mode_pa, Some(0x044B_62EC));
        assert_eq!(t.pp_gamma_type_pa, Some(0x044B_630D));
        assert_eq!(t.cc_out0_idx_pa, 0x0445_7EA0);
        assert_eq!(t.cc_out0_copy2_pa, 0x0445_84A2);
        assert_eq!(t.cc_out1_idx_pa, 0x0445_9120);
        assert_eq!(t.cc_out1_copy2_pa, 0x0445_9722);
        assert_eq!(t.cc_buf_idx_pa, 0x0454_EA77);

        let stub = get("a7c").unwrap();
        assert!(!stub.addresses_known);
        assert_eq!(stub.avcam_sha256_bytes(), None);
    }

    #[test]
    fn a7m3_404_is_verified_with_u16_ec() {
        let t = get("a7m3_404").unwrap();
        assert!(t.addresses_known);
        assert!(t.ec_is_u16);
        assert!(!get("a7c_203").unwrap().ec_is_u16);
        assert!(t.avcam_sha256_bytes().is_some());
        assert_eq!(t.ec_gamma_pa, 0x03E7_F7E2);
        assert_eq!(t.fc_gamma_pa, 0x03E8_0C28);
        assert_eq!(t.color_a0_pa, 0x0462_73C6);
        assert_eq!(t.color_b8_pa, 0x0462_8356);
        assert_eq!(t.record31_ec_pa, 0x03E7_D90C);
        assert_eq!(t.movie_cc_dispatch_va, 0x63D9_348A);
    }
}
