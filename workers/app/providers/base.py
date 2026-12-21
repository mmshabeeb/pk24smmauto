from abc import ABC, abstractmethod
from dataclasses import dataclass, field
from typing import List


@dataclass
class RewrittenCopy:
    poster_headline: str
    poster_subheadline: str
    category_badge: str
    detailed_description: str
    social_caption: str
    x_post_text: str
    hashtags: List[str] = field(default_factory=list)
    model_name: str = "mock"


@dataclass
class ImagePromptSpec:
    subject: str
    setting: str
    mood_lighting: str
    composition: str
    full_prompt: str


NO_TEXT_CONSTRAINT = (
    "Clean editorial photography or cinematic illustration background. "
    "Strictly NO text, NO words, NO letters, NO numbers, NO watermarks, NO logos, NO captions."
)


class RewriteProvider(ABC):
    @abstractmethod
    def rewrite(self, title: str, body_text: str, system_prompt: str) -> RewrittenCopy:
        raise NotImplementedError

    @abstractmethod
    def build_image_prompt(self, headline: str, summary: str) -> ImagePromptSpec:
        raise NotImplementedError


class ImageProvider(ABC):
    @abstractmethod
    def generate_background(self, prompt: str, width: int, height: int) -> bytes:
        raise NotImplementedError
