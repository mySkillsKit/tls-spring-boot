package com.myskillskit.tls.controller;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api")
public class TlsController {

    @GetMapping("/tls")
    public String hello() {
        return "TLS WORKS";
    }
}
