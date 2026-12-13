package example.health;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.core.env.Environment;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@SpringBootApplication
public class HealthApplication {
    public static void main(String[] args) {
        SpringApplication.run(HealthApplication.class, args);
    }
}

@RestController
class HealthController {
    private final String application;

    HealthController(Environment env) {
        application = env.getProperty("spring.application.name", "spring-health");
    }

    @GetMapping("/health")
    Health health() {
        return new Health("UP", application);
    }

    record Health(String status, String application) {}
}
